"""Speech generation service: cues, adapter invocation, mastering, export and history."""
from __future__ import annotations

import logging
import random
import re
import shutil
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import numpy as np

from ..audio import ffmpeg, processor, spectrum, wav
from ..config import StorageManager
from ..errors import AudioProcessingError, CapabilityError, ConflictError, NotFoundError, ValidationError
from ..expression import EMOTIONS_BY_ID, build_instruction, get_emotion, validate_controls
from ..model_adapters import SynthesisRequest
from ..model_manager import ModelManager
from ..storage.db import Database, new_id, utcnow
from ..storage.paths import ensure_within
from ..voice_manager import VoiceManager
from .jobs import JobContext, JobManager

log = logging.getLogger("velora.generation")

_VIDEO_TYPES = {
    ".mp4": "video/mp4",
    ".mkv": "video/x-matroska",
    ".mov": "video/quicktime",
    ".webm": "video/webm",
    ".avi": "video/x-msvideo",
}
CUE_RE = re.compile(r"\[([^\]]+)\]")
PAUSE_RE = re.compile(r"^(?:pause|silence)(?:\s+([0-9]*\.?[0-9]+)\s*(ms|s))?$", re.I)
UNSUPPORTED_DIRECTIVE_RE = re.compile(r"^[a-z][a-z_-]*$", re.I)
MALFORMED_PAUSE_RE = re.compile(r"^(?:pause|silence)\b", re.I)
BREATH_PAUSE_MS = 250
MAX_PAUSE_MS = 10_000
EMOTION_CUES = frozenset(EMOTIONS_BY_ID)
_SUPPORTED_CUES_HINT = (
    f"{', '.join(sorted(EMOTION_CUES))}, [pause <n>s|ms], [breath], [emphasis]"
)
_MIN_ANCHOR_DURATION_S = 0.25
_MIN_ANCHOR_RMS_DB = -50.0


def _is_valid_anchor(text: str, samples: np.ndarray, sample_rate: int, *, truncated: bool) -> bool:
    """Only anchor subsequent segments to clean, intelligible, non-truncated audio."""
    if truncated or sample_rate <= 0:
        return False
    if not any(ch.isalnum() for ch in text):
        return False
    mono = np.asarray(samples, dtype=np.float32).reshape(-1)
    if mono.size / float(sample_rate) < _MIN_ANCHOR_DURATION_S:
        return False
    rms = float(np.sqrt(np.mean(np.square(mono, dtype=np.float64))))
    if rms <= 10 ** (_MIN_ANCHOR_RMS_DB / 20.0):
        return False
    return True


@dataclass
class SpeechRequest:
    text: str
    model_id: str | None = None
    voice_id: str | None = None
    builtin_voice: str | None = None
    language: str = "en"
    emotion: str = "neutral"
    intensity: float = 0.7
    style: str | None = None
    instruction: str | None = None
    pace: float = 1.0
    pause_ms: int | None = None
    emphasis: bool = False
    seed: int | None = None
    cfg_value: float = 2.0
    inference_timesteps: int = 10
    auto_master: bool = True
    trim_silence: bool = True
    device: str = "auto"
    source: str = "generate"
    extra: dict[str, Any] = field(default_factory=dict)


def parse_cues(
    text: str,
    default_pause_ms: int = 350,
    warnings: list[str] | None = None,
) -> list[dict[str, Any]]:
    """Split text into speakable segments with pause/emotion cues.

    Supported cues: [pause 0.4s], [pause 400ms], [calm] (any emotion preset name),
    [breath], [emphasis] (marks the segment as emphasized).

    Single-word alphabetic tags not in EMOTION_CUES (e.g. [excited], [soft],
    [laughs]) are treated as unsupported direction cues rather than standalone
    speakable segments: they are stripped from TTS text and reported via
    ``warnings`` so engines never hallucinate non-speech audio trying to
    pronounce them. Multi-word or numeric bracketed text (e.g. [pause 300])
    remains inline inside the surrounding sentence rather than splitting it.
    """
    segments: list[dict[str, Any]] = []
    current_emotion: str | None = None
    pos = 0
    pending_pause_ms = 0
    emphasis = False
    buffer: list[str] = []

    def warn(msg: str) -> None:
        if warnings is not None and msg not in warnings:
            warnings.append(msg)

    def flush_buffer() -> None:
        nonlocal pending_pause_ms, emphasis
        combined = re.sub(r"\s+", " ", "".join(buffer)).strip()
        buffer.clear()
        if combined:
            segments.append(
                {
                    "text": combined,
                    # None means: use the requested default pause between segments.
                    "pause_after_ms": pending_pause_ms if pending_pause_ms > 0 else None,
                    "emotion_override": current_emotion,
                    "emphasis": emphasis,
                }
            )
            pending_pause_ms = 0
            emphasis = False

    def add_pause(ms: int) -> None:
        """A pause cue after a segment sets the gap after that segment; otherwise it is queued."""
        nonlocal pending_pause_ms
        ms = max(0, min(MAX_PAUSE_MS, ms))
        if segments and segments[-1]["pause_after_ms"] is None:
            segments[-1]["pause_after_ms"] = ms
        else:
            pending_pause_ms = max(0, min(MAX_PAUSE_MS, pending_pause_ms + ms))

    for match in CUE_RE.finditer(text):
        buffer.append(text[pos : match.start()])
        pos = match.end()
        cue = match.group(1).strip()
        pause_match = PAUSE_RE.match(cue)
        if pause_match:
            flush_buffer()
            value = float(pause_match.group(1)) if pause_match.group(1) else 0.4
            unit = (pause_match.group(2) or "s").lower()
            ms = int(value * 1000) if unit == "s" else int(value)
            add_pause(ms)
            continue
        low = cue.lower()
        if low in EMOTION_CUES:
            flush_buffer()
            current_emotion = low
            continue
        if low == "breath":
            flush_buffer()
            add_pause(BREATH_PAUSE_MS)
            continue
        if low == "emphasis":
            flush_buffer()
            emphasis = True
            continue
        if UNSUPPORTED_DIRECTIVE_RE.match(cue):
            # Avoid creating a standalone "[excited]" / "[soft]" segment that causes
            # TTS models to hallucinate screaming, laughing, or buzzing distortion.
            buffer.append(" ")
            warn(f"Unsupported inline cue [{cue}] ignored. Supported cues: {_SUPPORTED_CUES_HINT}.")
            continue
        if MALFORMED_PAUSE_RE.match(cue):
            warn(
                f"Malformed pause cue [{cue}] was left as literal text (expected a unit such as [pause 300ms] or [pause 0.3s])."
            )
        # Keep non-directive bracket text inline inside the current sentence.
        buffer.append(match.group(0))
    buffer.append(text[pos:])
    flush_buffer()
    # The last segment never gets a trailing gap.
    if segments:
        segments[-1]["pause_after_ms"] = 0
    return segments


def _trim_edge_silence(
    samples: np.ndarray,
    sample_rate: int,
    threshold_db: float = -58.0,
    pad_lead_ms: float = 40.0,
    pad_trail_ms: float = 80.0,
    frame_ms: float = 10.0,
    fade_ms: float = 8.0,
) -> np.ndarray:
    """Trim leading/trailing silence using short-window RMS energy.

    Uses frame RMS rather than single-sample peaks and preserves a generous
    trailing pad (80 ms default) of *real* audio samples so soft consonants
    (/s/, /t/, /f/, /k/) and natural decays are not clipped. Never appends
    artificial silence beyond the original array bounds.
    """
    arr = np.asarray(samples, dtype=np.float32)
    if arr.size == 0 or sample_rate <= 0:
        return arr
    mono = arr if arr.ndim == 1 else np.abs(arr).max(axis=1)
    frame = max(1, int(sample_rate * frame_ms / 1000.0))
    n_frames = (len(mono) + frame - 1) // frame
    threshold = 10 ** (threshold_db / 20.0)
    active_frames: list[int] = []
    for i in range(n_frames):
        chunk = mono[i * frame : min(len(mono), (i + 1) * frame)]
        rms = float(np.sqrt(np.mean(np.square(chunk, dtype=np.float64))))
        if rms > threshold:
            active_frames.append(i)
    if not active_frames:
        return arr
    lead_pad = int(sample_rate * pad_lead_ms / 1000.0)
    trail_pad = int(sample_rate * pad_trail_ms / 1000.0)
    first_sample = active_frames[0] * frame
    last_sample = min(len(mono), (active_frames[-1] + 1) * frame)
    start = max(0, first_sample - lead_pad)
    end = min(len(mono), last_sample + trail_pad)
    out = arr[start:end].copy()
    # Apply a gentle micro-fade only where we actually trimmed into the clip,
    # to avoid clicks without altering untouched ends.
    fade_n = min(len(out) // 4, int(sample_rate * fade_ms / 1000.0))
    if end < len(mono) and fade_n > 1:
        ramp = np.linspace(1.0, 0.0, fade_n, dtype=np.float32)
        if out.ndim == 2:
            ramp = ramp[:, None]
        out[-fade_n:] *= ramp
    if start > 0 and fade_n > 1:
        ramp = np.linspace(0.0, 1.0, fade_n, dtype=np.float32)
        if out.ndim == 2:
            ramp = ramp[:, None]
        out[:fade_n] *= ramp
    return out


class GenerationService:
    def __init__(
        self,
        db: Database,
        storage: StorageManager,
        models: ModelManager,
        voices: VoiceManager,
        jobs: JobManager,
    ):
        self.db = db
        self.storage = storage
        self.models = models
        self.voices = voices
        self.jobs = jobs

    # --- assets ------------------------------------------------------------
    def asset_path(self, asset: dict[str, Any]) -> Path:
        return ensure_within(self.storage.dir("generated") / asset["path"], self.storage.dir("generated"))

    def get_asset(self, asset_id: str) -> dict[str, Any]:
        row = self.db.query_one("SELECT * FROM audio_assets WHERE id = ?", (asset_id,))
        if not row:
            raise NotFoundError(f"Audio asset not found: {asset_id}")
        return self._normalize_asset(row)

    @staticmethod
    def _normalize_asset(row: dict[str, Any]) -> dict[str, Any]:
        import json

        row = dict(row)
        if isinstance(row.get("meta"), str):
            try:
                row["meta"] = json.loads(row["meta"])
            except ValueError:
                row["meta"] = {}
        # Expose normalized lowercase file extension so UI clients show real formats (WAV/MP3/FLAC/OGG).
        if not row.get("format"):
            path_str = str(row.get("path") or row.get("filename") or "")
            ext = Path(path_str).suffix.lower().lstrip(".")
            if ext:
                row["format"] = ext
        return row

    def _register_asset(self, path: Path, *, source: str, job_id: str | None = None, meta: dict[str, Any] | None = None) -> dict[str, Any]:
        suffix = path.suffix.lower()
        if suffix in _VIDEO_TYPES:
            # Dubbing exports are video files, not audio: read their metadata with FFprobe.
            try:
                media = ffmpeg.probe(path)
            except Exception as exc:  # noqa: BLE001
                raise AudioProcessingError(f"Cannot read media file {path.name}: {exc}") from exc
            duration = round(float(media.get("duration") or 0.0), 3)
            sr = int(media.get("sample_rate") or 0)
            channels = int(media.get("channels") or 0)
        else:
            samples, sr = wav.load_audio(path)
            mono = wav.to_mono(samples)
            duration = round(len(mono) / float(sr), 3)
            channels = 1 if samples.ndim == 1 else int(samples.shape[1])
        asset_id = new_id("asset")
        stored_name = f"{asset_id}{suffix}"
        target = self.storage.dir("generated") / stored_name
        if path.resolve() != target.resolve():
            shutil.move(str(path), str(target))
        row = {
            "id": asset_id,
            "path": stored_name,
            "filename": path.name,
            "media_type": _media_type(target.suffix),
            "duration": duration,
            "sample_rate": sr,
            "channels": channels,
            "size_bytes": target.stat().st_size,
            "source": source,
            "job_id": job_id,
            "meta": meta or {},
            "created_at": utcnow(),
        }
        self.db.insert("audio_assets", row)
        return self.get_asset(asset_id)

    def waveform(self, asset_id: str, buckets: int = 140) -> list[float]:
        asset = self.get_asset(asset_id)
        path = self.asset_path(asset)
        if not path.exists():
            raise NotFoundError("Audio file is missing from storage.")
        samples, _sr = wav.load_audio(path)
        return spectrum.waveform_peaks(wav.to_mono(samples), buckets)

    def history(self, limit: int = 30) -> list[dict[str, Any]]:
        rows = self.db.query(
            "SELECT * FROM audio_assets WHERE source IN ('generate','expression','preview','export') ORDER BY created_at DESC LIMIT ?",
            (limit,),
        )
        return [self._normalize_asset(r) for r in rows]

    def delete_asset(self, asset_id: str) -> None:
        asset = self.get_asset(asset_id)
        path = self.asset_path(asset)
        path.unlink(missing_ok=True)
        self.db.delete("audio_assets", asset_id)

    # --- synthesis ---------------------------------------------------------
    def synthesize(self, req: SpeechRequest, ctx: JobContext | None = None) -> dict[str, Any]:
        started = time.perf_counter()
        text = (req.text or "").strip()
        if not text:
            raise ValidationError("Text is required.")
        if len(text) > 20_000:
            raise ValidationError("Text is longer than the 20,000 character limit. Split it into blocks.")

        def progress(pct: float, msg: str) -> None:
            if ctx:
                ctx.progress(pct, msg)

        progress(5, "Preparing model")
        adapter = self.models.ensure_loaded(req.model_id, device=req.device)
        caps = adapter.spec.capabilities

        voice = None
        reference_audio: str | None = None
        if req.voice_id:
            voice = self.voices.get(req.voice_id)
            ref_path = self.voices._resolve(voice.get("reference_path"))
            if ref_path and ref_path.exists():
                reference_audio = str(ref_path)
            if voice.get("language") and req.language in (None, "", "auto"):
                req.language = voice["language"]

        language = (req.language or "en").lower()
        lang_code = language.split("-")[0]
        if language not in ("auto", "") and caps.supported_languages and lang_code not in caps.supported_languages:
            raise CapabilityError(
                f"Language '{req.language}' is not supported by {adapter.spec.name}.",
                hint=f"Supported languages: {', '.join(caps.supported_languages)}",
                details={"supported_languages": caps.supported_languages},
            )

        preset = get_emotion(req.emotion)
        pause_ms = req.pause_ms if req.pause_ms is not None else preset.pause_ms
        validate_controls(
            caps,
            emotion=req.emotion,
            instruction=req.instruction,
            emphasis=req.emphasis,
            pace=req.pace,
            request_reference=bool(reference_audio),
        )
        if req.builtin_voice:
            if not caps.builtin_voices or req.builtin_voice not in caps.builtin_voices:
                raise ValidationError(
                    f"Unknown voice or built-in voice: {req.builtin_voice}",
                    hint="Pass a voice_id from GET /v1/voices, or a supported built-in voice name.",
                    details={"builtin_voices": caps.builtin_voices},
                )

        warnings: list[str] = []
        segments = parse_cues(text, default_pause_ms=pause_ms, warnings=warnings)
        if not segments:
            detail = f" {' '.join(warnings)}" if warnings else ""
            raise ValidationError(f"No speakable text found after removing cues.{detail}")

        pieces: list[np.ndarray] = []
        sample_rate: int | None = None
        engine_attempts = 0
        truncated_warning = False
        tail_vs_speech_db: float | None = None
        # Keep one deterministic session seed across every segment of a single generation
        # so multi-segment speech never randomly shifts voice identity or style.
        session_seed = int(req.seed) if req.seed is not None else random.randrange(2**31 - 1)
        supports_continuation = bool(getattr(adapter, "supports_continuation", False))
        anchor_path: Path | None = None
        anchor_text: str | None = None
        anchor_emotion: str | None = None
        speaker_anchored = False
        anchor_mode = "none"
        try:
            for idx, seg in enumerate(segments):
                if ctx:
                    ctx.check_cancel()
                progress(10 + (80.0 * idx / max(1, len(segments))), f"Synthesizing segment {idx + 1} of {len(segments)}")
                seg_emotion = seg.get("emotion_override") or preset.id
                if seg.get("emotion_override") and not (caps.emotion_control or caps.style_instructions):
                    msg = f"Inline cue [{seg['emotion_override']}] ignored: {adapter.spec.name} does not support emotion cues."
                    if msg not in warnings:
                        warnings.append(msg)
                if seg.get("emphasis") and not caps.emphasis:
                    msg = f"Inline cue [emphasis] ignored: {adapter.spec.name} does not support emphasis cues."
                    if msg not in warnings:
                        warnings.append(msg)
                instruction = None
                if caps.style_instructions:
                    instruction = build_instruction(
                        emotion=seg_emotion,
                        intensity=req.intensity,
                        style=req.style,
                        custom_instruction=req.instruction,
                    ) or None
                seg_reference_audio = reference_audio
                seg_prompt_audio: str | None = None
                seg_prompt_text: str | None = None
                if anchor_path is not None:
                    same_emotion = seg_emotion == anchor_emotion
                    if supports_continuation and same_emotion and anchor_text:
                        # Continue the anchor segment's exact acoustic delivery (whisper, calm,
                        # breathiness, pacing). Keep reference_audio if the user provided
                        # one (combined ref_continuation mode) to lock speaker identity.
                        seg_prompt_audio = str(anchor_path)
                        seg_prompt_text = anchor_text
                        anchor_mode = "ref_continuation" if reference_audio else "continuation"
                    elif seg_reference_audio is None:
                        # Inline emotion changed without user reference audio: anchor
                        # timbre only so the new emotion instruction can take effect.
                        seg_reference_audio = str(anchor_path)
                        anchor_mode = "reference"
                syn_req = SynthesisRequest(
                    text=seg["text"],
                    language=lang_code,
                    reference_audio=seg_reference_audio,
                    prompt_audio=seg_prompt_audio,
                    prompt_text=seg_prompt_text,
                    builtin_voice=req.builtin_voice,
                    emotion=seg_emotion,
                    instruction=instruction,
                    pace=req.pace,
                    pause_ms=pause_ms,
                    emphasis=bool(seg.get("emphasis")),
                    seed=session_seed,
                    cfg_value=req.cfg_value,
                    inference_timesteps=req.inference_timesteps,
                )
                result = adapter.synthesize(syn_req)
                seg_truncated = False
                if isinstance(result.meta, dict):
                    engine_attempts += int(result.meta.get("attempts") or 1)
                    if result.meta.get("truncated_warning"):
                        seg_truncated = True
                        truncated_warning = True
                        warnings.append(
                            f"Segment {idx + 1} may have ended abruptly (engine stopped before natural decay)."
                        )
                    if "tail_vs_speech_db" in result.meta:
                        tail_vs_speech_db = float(result.meta["tail_vs_speech_db"])
                else:
                    engine_attempts += 1
                chunk = np.asarray(result.samples, dtype=np.float32)
                if chunk.ndim == 2:
                    chunk = chunk.mean(axis=1)
                if sample_rate is None:
                    sample_rate = int(result.sample_rate)
                elif int(result.sample_rate) != sample_rate:
                    # Resample through FFmpeg to keep a single sample rate.
                    tmp_in = self.storage.dir("cache") / f".resample-{new_id('r')}.wav"
                    tmp_out = tmp_in.with_name(tmp_in.stem + "-out.wav")
                    try:
                        wav.save_audio(tmp_in, chunk, int(result.sample_rate))
                        ffmpeg.convert_audio(tmp_in, tmp_out, sample_rate=sample_rate, channels=1)
                        chunk, _ = wav.load_audio(tmp_out)
                    finally:
                        tmp_in.unlink(missing_ok=True)
                        tmp_out.unlink(missing_ok=True)
                # Save the first clean, non-truncated spoken segment as the acoustic anchor
                # so a failed/abrupt/degenerate segment never poisons subsequent segments.
                if (
                    anchor_path is None
                    and idx < len(segments) - 1
                    and (supports_continuation or (reference_audio is None and caps.zero_shot_cloning))
                    and _is_valid_anchor(seg["text"], chunk, sample_rate, truncated=seg_truncated)
                ):
                    anchor_path = self.storage.dir("cache") / f".anchor-{new_id('a')}.wav"
                    wav.save_audio(anchor_path, chunk, sample_rate)
                    # Add trailing space because VoxCPM2 concatenates prompt_text + target_text verbatim.
                    anchor_text = seg["text"].rstrip() + " "
                    anchor_emotion = seg_emotion
                    speaker_anchored = True
                pieces.append(chunk)
                explicit_gap = seg.get("pause_after_ms")
                gap_ms = int(pause_ms if explicit_gap is None else explicit_gap)
                if idx < len(segments) - 1 and gap_ms > 0:
                    pieces.append(np.zeros(int(sample_rate * gap_ms / 1000), dtype=np.float32))
        finally:
            if anchor_path is not None:
                anchor_path.unlink(missing_ok=True)

        if sample_rate is None or not pieces:
            raise ValidationError("Synthesis produced no audio.")
        audio = np.concatenate([np.asarray(p, dtype=np.float32).reshape(-1) for p in pieces])
        if req.trim_silence:
            audio = _trim_edge_silence(audio, sample_rate)
        if audio.size == 0:
            raise ValidationError("Synthesis produced empty audio.")

        progress(90, "Mastering audio")
        tmp_dir = self.storage.dir("cache")
        raw_path = tmp_dir / f".raw-{new_id('a')}.wav"
        wav.save_audio(raw_path, audio, sample_rate)
        mastered_path = raw_path
        lufs = spectrum.estimate_lufs(audio)
        if req.auto_master:
            if ffmpeg.ffmpeg_available():
                norm_path = tmp_dir / f".norm-{new_id('a')}.wav"
                try:
                    ffmpeg.loudnorm(raw_path, norm_path, target_lufs=-16.0)
                    mastered_path = norm_path
                except Exception as exc:  # noqa: BLE001
                    log.warning("loudnorm failed, using peak normalization instead: %s", exc)
                    audio = processor.normalize(audio, target_db=-1.5)
                    wav.save_audio(raw_path, audio, sample_rate)
            else:
                audio = processor.normalize(audio, target_db=-1.5)
                wav.save_audio(raw_path, audio, sample_rate)
        final_samples, final_sr = wav.load_audio(mastered_path)
        final_mono = wav.to_mono(final_samples)
        lufs = spectrum.estimate_lufs(final_mono)
        peak_db = round(spectrum.peak_db(final_mono), 2)

        out_dir = self.storage.dir("generated")
        final_tmp = out_dir / f".gen-{new_id('g')}.wav"
        shutil.copyfile(mastered_path, final_tmp)
        raw_path.unlink(missing_ok=True)
        if mastered_path != raw_path:
            mastered_path.unlink(missing_ok=True)

        asset_meta = {
            "model_id": adapter.spec.id,
            "model_name": adapter.spec.name,
            "voice_id": req.voice_id,
            "voice_name": voice["name"] if voice else req.builtin_voice,
            "language": req.language,
            "emotion": preset.id,
            "text": text,
            "lufs": lufs,
            "peak_db": peak_db,
            "elapsed_seconds": round(time.perf_counter() - started, 2),
            "seed": req.seed,
            "session_seed": session_seed,
            "speaker_anchored": speaker_anchored,
            "anchor_mode": anchor_mode,
            "sample_rate": final_sr,
            "attempts": engine_attempts,
            "truncated_warning": truncated_warning,
        }
        if tail_vs_speech_db is not None:
            asset_meta["tail_vs_speech_db"] = tail_vs_speech_db
        if warnings:
            asset_meta["warnings"] = warnings
        asset = self._register_asset(
            final_tmp,
            source=req.source,
            meta=asset_meta,
        )
        meta = asset["meta"]
        elapsed = time.perf_counter() - started
        rtf = round(elapsed / max(asset["duration"], 1e-6), 3)
        meta["rtf"] = rtf
        self.db.update("audio_assets", asset["id"], {"meta": meta})
        progress(100, "Done")
        result = self._normalize_asset(self.get_asset(asset["id"]))
        result["lufs"] = lufs
        result["peak_db"] = peak_db
        result["rtf"] = rtf
        result["elapsed_seconds"] = meta["elapsed_seconds"]
        result["truncated_warning"] = truncated_warning
        if warnings:
            result["warnings"] = warnings
        return result

    def submit(self, req: SpeechRequest) -> dict[str, Any]:
        if not (req.text or "").strip():
            raise ValidationError("Text is required.")
        params = {k: v for k, v in req.__dict__.items()}
        return self.jobs.create("speech", params, lambda ctx: self.synthesize(req, ctx))

    def export(
        self,
        asset_id: str,
        *,
        fmt: str = "wav",
        sample_rate: int | None = None,
        channels: int | None = None,
        bitrate: str | None = None,
        normalize_lufs: float | None = None,
        filename: str | None = None,
    ) -> dict[str, Any]:
        asset = self.get_asset(asset_id)
        source = self.asset_path(asset)
        if not source.exists():
            raise NotFoundError("Audio file is missing from storage.")
        fmt = fmt.lower().lstrip(".")
        if fmt not in {"wav", "mp3", "flac", "ogg"}:
            raise ValidationError(f"Unsupported export format: {fmt}")
        out_name = Path(filename or f"{Path(asset['filename']).stem}.{fmt}").name
        if not out_name.lower().endswith("." + fmt):
            out_name = f"{out_name}.{fmt}"
        tmp_dir = self.storage.dir("cache")
        work = tmp_dir / f".export-{new_id('e')}{source.suffix}"
        shutil.copyfile(source, work)
        try:
            if normalize_lufs is not None:
                normed = tmp_dir / f".export-norm-{new_id('e')}.wav"
                ffmpeg.loudnorm(work, normed, target_lufs=float(normalize_lufs))
                work.unlink(missing_ok=True)
                work = normed
            needs_convert = (
                fmt != source.suffix.lower().lstrip(".")
                or bool(sample_rate)
                or bool(channels)
                or fmt == "mp3"
            )
            if needs_convert:
                target = tmp_dir / f".export-out-{new_id('e')}.{fmt}"
                ffmpeg.convert_audio(work, target, sample_rate=sample_rate, channels=channels, bitrate=bitrate)
            else:
                target = work.with_name(f".export-out-{new_id('e')}.{fmt}")
                shutil.copyfile(work, target)
            target_named = target.with_name(out_name)
            target.replace(target_named)
            exported = self._register_asset(target_named, source="export", meta={"source_asset": asset_id})
            return exported
        finally:
            work.unlink(missing_ok=True)

    def preview_voice(self, voice_id: str, text: str = "", model_id: str | None = None, language: str | None = None) -> dict[str, Any]:
        voice = self.voices.get(voice_id)
        sample_text = text.strip() or (
            f"Hello, this is {voice['name'].split('—')[0].strip()}. Listen closely: every voice carries its own signature."
        )
        req = SpeechRequest(
            text=sample_text,
            model_id=model_id,
            voice_id=voice_id,
            language=language or voice.get("language") or "en",
            emotion="neutral",
            auto_master=True,
            trim_silence=True,
            source="preview",
        )
        return self.submit(req)


def _media_type(suffix: str) -> str:
    return {
        ".wav": "audio/wav",
        ".mp3": "audio/mpeg",
        ".flac": "audio/flac",
        ".ogg": "audio/ogg",
        **_VIDEO_TYPES,
    }.get(suffix.lower(), "application/octet-stream")
