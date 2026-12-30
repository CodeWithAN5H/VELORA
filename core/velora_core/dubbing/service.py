"""Dubbing Studio pipeline: import, extract, transcribe, diarize, translate, map, synthesize, sync, mix, export."""
from __future__ import annotations

import logging
import shutil
from pathlib import Path
from typing import Any

import numpy as np

from ..audio import ffmpeg, processor, wav
from ..config import StorageManager
from ..errors import EngineUnavailableError, NotFoundError, ValidationError
from ..generation.jobs import JobContext, JobManager
from ..generation.service import GenerationService, SpeechRequest
from ..storage.db import Database, new_id, utcnow
from ..storage.paths import ALLOWED_UPLOAD_EXT, ALLOWED_VIDEO_EXT, ensure_within, safe_filename, validate_extension
from .adapters import (
    DiarizationAdapter,
    TranscriptionAdapter,
    TranslationAdapter,
    get_diarizer,
    get_separator,
    get_transcriber,
    get_translator,
)

log = logging.getLogger("velora.dubbing")


def _srt_time(seconds: float) -> str:
    ms = int(round(max(0.0, seconds) * 1000))
    h, rem = divmod(ms, 3600_000)
    m, rem = divmod(rem, 60_000)
    s, ms = divmod(rem, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def _vtt_time(seconds: float) -> str:
    return _srt_time(seconds).replace(",", ".")


def build_subtitles(segments: list[dict[str, Any]], fmt: str = "srt", use_translation: bool = True) -> str:
    blocks: list[str] = []
    if fmt == "vtt":
        blocks.append("WEBVTT\n")
    idx = 1
    for seg in segments:
        text = (seg.get("translated_text") or seg.get("source_text") or "").strip() if use_translation else (seg.get("source_text") or "").strip()
        if not text:
            continue
        start, end = float(seg["start"]), float(seg["end"])
        if end <= start:
            end = start + 1.0
        if fmt == "vtt":
            blocks.append(f"{_vtt_time(start)} --> {_vtt_time(end)}\n{text}\n")
        else:
            blocks.append(f"{idx}\n{_srt_time(start)} --> {_srt_time(end)}\n{text}\n")
        idx += 1
    return "\n".join(blocks)


class DubbingService:
    def __init__(self, db: Database, storage: StorageManager, generation: GenerationService, jobs: JobManager):
        self.db = db
        self.storage = storage
        self.generation = generation
        self.jobs = jobs

    # --- helpers -----------------------------------------------------------
    def workdir(self, dubbing_id: str) -> Path:
        return self.storage.dir("projects") / "dubbing" / dubbing_id

    def _row(self, dubbing_id: str) -> dict[str, Any]:
        row = self.db.query_one("SELECT * FROM dubbing_jobs WHERE id = ?", (dubbing_id,))
        if not row:
            raise NotFoundError(f"Dubbing job not found: {dubbing_id}")
        return self._normalize(row)

    @staticmethod
    def _normalize(row: dict[str, Any]) -> dict[str, Any]:
        import json

        row = dict(row)
        if isinstance(row.get("meta"), str):
            try:
                row["meta"] = json.loads(row["meta"])
            except ValueError:
                row["meta"] = {}
        if isinstance(row.get("error"), str) and row["error"]:
            try:
                row["error"] = json.loads(row["error"])
            except ValueError:
                row["error"] = {"code": "error", "message": row["error"]}
        return row

    def _set(self, dubbing_id: str, **fields: Any) -> None:
        fields["updated_at"] = utcnow()
        self.db.update("dubbing_jobs", dubbing_id, fields)

    def _segment(self, segment_id: str) -> dict[str, Any]:
        row = self.db.query_one(
            """
            SELECT s.*, v.name AS voice_name, a.path AS audio_path
            FROM dubbing_segments s
            LEFT JOIN voices v ON v.id = s.voice_id
            LEFT JOIN audio_assets a ON a.id = s.audio_asset_id
            WHERE s.id = ?
            """,
            (segment_id,),
        )
        if not row:
            raise NotFoundError(f"Dubbing segment not found: {segment_id}")
        return self._normalize(row)

    # --- step 1: import ----------------------------------------------------
    def import_video(self, filename: str, data: bytes, target_language: str = "es", title: str | None = None) -> dict[str, Any]:
        if not data:
            raise ValidationError("Uploaded file is empty.")
        safe = safe_filename(filename)
        ext = validate_extension(safe, ALLOWED_UPLOAD_EXT)
        did = new_id("dub")
        work = self.workdir(did)
        work.mkdir(parents=True, exist_ok=True)
        source = work / f"source{ext}"
        source.write_bytes(data)
        if not ffmpeg.ffmpeg_available():
            shutil.rmtree(work, ignore_errors=True)
            raise EngineUnavailableError("FFmpeg is not available on PATH.", hint="Install FFmpeg to import video and audio.")
        try:
            media = ffmpeg.probe(source)
        except Exception as exc:  # noqa: BLE001
            shutil.rmtree(work, ignore_errors=True)
            raise ValidationError(f"FFmpeg could not read the uploaded file: {exc}") from exc
        if not media["has_audio"]:
            shutil.rmtree(work, ignore_errors=True)
            raise ValidationError("The uploaded file has no audio track to dub.")
        now = utcnow()
        has_video = bool(media["has_video"])
        row = {
            "id": did,
            "source_path": f"{did}/source{ext}",
            "title": title or Path(safe).stem,
            "status": "imported",
            "source_language": None,
            "target_language": target_language or "es",
            "current_step": "imported",
            "error": None,
            "meta": {"media": media, "has_video": has_video, "source_filename": safe},
            "created_at": now,
            "updated_at": now,
        }
        self.db.insert("dubbing_jobs", row)
        try:
            ffmpeg.make_preview_frame(source, work / "preview.png", at_seconds=min(1.0, max(0.0, media["duration"] / 3)))
            self._set(did, meta={**row["meta"], "preview": f"{did}/preview.png"})
        except Exception as exc:  # noqa: BLE001
            log.info("Preview frame not generated: %s", exc)
        return self.get(did)

    def source_file(self, dubbing_id: str) -> Path:
        row = self._row(dubbing_id)
        rel = Path(row["source_path"])
        # source_path is stored as "<dubbing_id>/source.<ext>" relative to workdir().
        return ensure_within(self.storage.dir("projects") / "dubbing" / rel, self.storage.dir("projects"))

    def preview_path(self, dubbing_id: str) -> Path | None:
        row = self._row(dubbing_id)
        preview = row["meta"].get("preview")
        if not preview:
            return None
        path = ensure_within(self.storage.dir("projects") / "dubbing" / preview, self.storage.dir("projects"))
        return path if path.exists() else None

    def list(self, limit: int = 50) -> list[dict[str, Any]]:
        rows = self.db.query("SELECT * FROM dubbing_jobs ORDER BY created_at DESC LIMIT ?", (limit,))
        return [self._normalize(r) for r in rows]

    def get(self, dubbing_id: str) -> dict[str, Any]:
        row = self._row(dubbing_id)
        row["segments"] = self.segments(dubbing_id)
        return row

    def delete(self, dubbing_id: str) -> None:
        self._row(dubbing_id)
        self.db.delete("dubbing_jobs", dubbing_id)
        shutil.rmtree(self.workdir(dubbing_id), ignore_errors=True)

    def segments(self, dubbing_id: str) -> list[dict[str, Any]]:
        rows = self.db.query(
            """
            SELECT s.*, v.name AS voice_name, a.path AS audio_path
            FROM dubbing_segments s
            LEFT JOIN voices v ON v.id = s.voice_id
            LEFT JOIN audio_assets a ON a.id = s.audio_asset_id
            WHERE s.dubbing_id = ?
            ORDER BY s.start, s.position, s.rowid
            """,
            (dubbing_id,),
        )
        return [self._normalize(r) for r in rows]

    # --- step 2: audio extraction -----------------------------------------
    def extract_audio(self, dubbing_id: str, sample_rate: int = 16000) -> dict[str, Any]:
        self._row(dubbing_id)
        source = self.source_file(dubbing_id)
        work = self.workdir(dubbing_id)
        audio_path = work / "source_audio.wav"
        ffmpeg.extract_audio(source, audio_path, sample_rate=sample_rate, channels=1)
        meta = self._row(dubbing_id)["meta"]
        meta["audio_path"] = f"{dubbing_id}/source_audio.wav"
        self._set(dubbing_id, status="audio_extracted", current_step="audio_extracted", meta=meta, error=None)
        return self._row(dubbing_id)

    # --- step 3: transcription ---------------------------------------------
    def transcribe(
        self,
        dubbing_id: str,
        *,
        language: str | None = None,
        word_timestamps: bool = False,
        model_size: str = "small",
        engine: str | None = None,
        transcriber: TranscriptionAdapter | None = None,
        ctx: JobContext | None = None,
    ) -> dict[str, Any]:
        row = self._row(dubbing_id)
        work = self.workdir(dubbing_id)
        audio_path = work / "source_audio.wav"
        if not audio_path.exists():
            self.extract_audio(dubbing_id)
        if ctx:
            ctx.progress(10, "Transcribing speech")
        self._set(dubbing_id, status="transcribing", current_step="transcribe", error=None)
        adapter = transcriber or get_transcriber(engine=engine, model_size=model_size)
        ok, reason = adapter.available()
        if not ok:
            self._set(dubbing_id, status="error", error={"code": "engine_unavailable", "message": reason})
            raise EngineUnavailableError(reason, hint="Install faster-whisper: pip install faster-whisper")
        try:
            result = adapter.transcribe(str(audio_path), language=language, word_timestamps=word_timestamps)
        except Exception as exc:  # noqa: BLE001
            self._set(dubbing_id, status="error", error={"code": "transcription_failed", "message": str(exc)})
            raise
        if ctx:
            ctx.progress(80, "Saving segments")
        self.db.execute("DELETE FROM dubbing_segments WHERE dubbing_id = ?", (dubbing_id,))
        for idx, seg in enumerate(result["segments"]):
            self.db.insert(
                "dubbing_segments",
                {
                    "id": new_id("seg"),
                    "dubbing_id": dubbing_id,
                    "position": idx,
                    "start": seg["start"],
                    "end": seg["end"],
                    "speaker": seg.get("speaker") or "Speaker 1",
                    "character_name": "",
                    "voice_id": None,
                    "source_text": seg["text"],
                    "translated_text": "",
                    "emotion": "neutral",
                    "instruction": "",
                    "status": "pending",
                    "audio_asset_id": None,
                    "generated_duration": 0.0,
                    "meta": {"words": seg.get("words")} if seg.get("words") else {},
                },
            )
        meta = row["meta"]
        meta["transcript"] = {
            "language": result.get("language"),
            "language_probability": result.get("language_probability"),
            "engine": result.get("engine") or adapter.name,
            "model": result.get("model"),
            "word_timestamps": word_timestamps,
        }
        self._set(
            dubbing_id,
            status="transcribed",
            current_step="transcribe",
            source_language=result.get("language"),
            meta=meta,
        )
        return {"dubbing_id": dubbing_id, "language": result.get("language"), "segments": self.segments(dubbing_id)}

    def start_transcribe(self, dubbing_id: str, **kwargs: Any) -> dict[str, Any]:
        self._row(dubbing_id)
        return self.jobs.create(
            "dubbing_transcribe",
            {"dubbing_id": dubbing_id, **{k: v for k, v in kwargs.items() if k in {"language", "word_timestamps", "model_size", "engine"}}},
            lambda ctx: self.transcribe(dubbing_id, ctx=ctx, **{k: v for k, v in kwargs.items() if k != "transcriber"}),
        )

    # --- step 4: diarization -----------------------------------------------
    def diarize(
        self,
        dubbing_id: str,
        *,
        engine: str | None = None,
        diarizer: DiarizationAdapter | None = None,
        ctx: JobContext | None = None,
    ) -> dict[str, Any]:
        row = self._row(dubbing_id)
        segments = self.segments(dubbing_id)
        if not segments:
            raise ValidationError("Transcribe the audio before speaker diarization.")
        adapter = diarizer or get_diarizer(engine)
        ok, reason = adapter.available()
        if not ok:
            raise EngineUnavailableError(reason)
        audio_path = self.workdir(dubbing_id) / "source_audio.wav"
        if ctx:
            ctx.progress(20, "Detecting speakers")
        labeled = adapter.diarize(str(audio_path), segments)
        for seg in labeled:
            self.db.update("dubbing_segments", seg["id"], {"speaker": seg.get("speaker") or "Speaker 1"})
        meta = row["meta"]
        same = {s.get("speaker") for s in labeled}
        meta["diarization"] = {
            "engine": adapter.name,
            "speakers": sorted(same),
            "note": "Review speaker labels; automatic diarization can be wrong." if len(same) > 1 or adapter.name != "single-speaker" else "Fallback diarizer: assign speakers manually.",
        }
        self._set(dubbing_id, status="diarized", current_step="diarize", meta=meta)
        return {"dubbing_id": dubbing_id, "speakers": sorted(same), "segments": self.segments(dubbing_id), "engine": adapter.name}

    # --- step 5: translation -----------------------------------------------
    def translate(
        self,
        dubbing_id: str,
        target_language: str,
        *,
        provider: str | None = None,
        translator: TranslationAdapter | None = None,
    ) -> dict[str, Any]:
        row = self._row(dubbing_id)
        segments = self.segments(dubbing_id)
        if not segments:
            raise ValidationError("Transcribe the audio before translation.")
        adapter = translator or get_translator(provider)
        source_language = row.get("source_language") or "en"
        texts = [seg.get("source_text") or "" for seg in segments]
        translated = adapter.translate(texts, source_language, target_language)
        for seg, text in zip(segments, translated):
            self.db.update("dubbing_segments", seg["id"], {"translated_text": text})
        meta = row["meta"]
        meta["translation"] = {"provider": adapter.name, "source_language": source_language, "target_language": target_language}
        self._set(dubbing_id, status="translated", current_step="translate", target_language=target_language, meta=meta)
        return {"dubbing_id": dubbing_id, "provider": adapter.name, "segments": self.segments(dubbing_id)}

    def start_translate(self, dubbing_id: str, target_language: str, provider: str | None = None) -> dict[str, Any]:
        self._row(dubbing_id)
        return self.jobs.create(
            "dubbing_translate",
            {"dubbing_id": dubbing_id, "target_language": target_language, "provider": provider},
            lambda ctx: (ctx.progress(30, "Translating dialogue"), self.translate(dubbing_id, target_language, provider=provider))[1],
        )

    # --- step 6: segment correction ---------------------------------------
    def update_segment(self, segment_id: str, **fields: Any) -> dict[str, Any]:
        current = self._segment(segment_id)
        allowed = {
            "start", "end", "speaker", "character_name", "voice_id", "source_text", "translated_text",
            "emotion", "instruction", "status",
        }
        data = {k: v for k, v in fields.items() if k in allowed}
        if "start" in data or "end" in data:
            start = float(data.get("start", current["start"]))
            end = float(data.get("end", current["end"]))
            if end <= start:
                raise ValidationError("Segment end must be greater than start.")
        if "voice_id" in data and data["voice_id"]:
            self.generation.voices.get(data["voice_id"])
        self.db.update("dubbing_segments", segment_id, data)
        self._set(current["dubbing_id"], current_step="edit")
        return self._segment(segment_id)

    def add_segment(self, dubbing_id: str, start: float, end: float, text: str, speaker: str = "Speaker 1", **extra: Any) -> dict[str, Any]:
        self._row(dubbing_id)
        if end <= start:
            raise ValidationError("Segment end must be greater than start.")
        existing = self.segments(dubbing_id)
        sid = new_id("seg")
        self.db.insert(
            "dubbing_segments",
            {
                "id": sid,
                "dubbing_id": dubbing_id,
                "position": len(existing),
                "start": float(start),
                "end": float(end),
                "speaker": speaker,
                "character_name": extra.get("character_name", ""),
                "voice_id": extra.get("voice_id"),
                "source_text": text,
                "translated_text": extra.get("translated_text", ""),
                "emotion": extra.get("emotion", "neutral"),
                "instruction": extra.get("instruction", ""),
                "status": "pending",
                "audio_asset_id": None,
                "generated_duration": 0.0,
                "meta": {},
            },
        )
        return self._segment(sid)

    def delete_segment(self, segment_id: str) -> None:
        self._segment(segment_id)
        self.db.delete("dubbing_segments", segment_id)

    def assign_voice(self, dubbing_id: str, speaker: str, voice_id: str | None, character_name: str | None = None) -> int:
        """Map every segment of a speaker label to a voice profile."""
        self._row(dubbing_id)
        if voice_id:
            self.generation.voices.get(voice_id)
        rows = self.segments(dubbing_id)
        count = 0
        for seg in rows:
            if seg["speaker"] == speaker:
                self.db.update(
                    "dubbing_segments",
                    seg["id"],
                    {"voice_id": voice_id, **({"character_name": character_name} if character_name is not None else {})},
                )
                count += 1
        return count

    # --- step 7-9: generation, timing, mixing -----------------------------
    def _apply_tempo(self, src: Path, dst: Path, tempo: float) -> Path:
        """Time-stretch with FFmpeg atempo (pitch preserved). tempo > 1 speeds up."""
        tempo = max(0.75, min(1.35, tempo))
        filters: list[str] = []
        remaining = tempo
        while remaining > 2.0:
            filters.append("atempo=2.0")
            remaining /= 2.0
        while remaining < 0.5:
            filters.append("atempo=0.5")
            remaining /= 0.5
        filters.append(f"atempo={remaining:.4f}")
        ffmpeg._run(["ffmpeg", "-y", "-i", str(src), "-filter:a", ",".join(filters), str(dst)])
        return dst

    def generate_segment(
        self,
        segment_id: str,
        *,
        model_id: str | None = None,
        auto_fit: bool = False,
        ctx: JobContext | None = None,
    ) -> dict[str, Any]:
        seg = self._segment(segment_id)
        job_row = self._row(seg["dubbing_id"])
        text = (seg.get("translated_text") or seg.get("source_text") or "").strip()
        if not text:
            raise ValidationError("Segment has no text to synthesize.")
        # The target model decides whether a voice profile can be used: applying a
        # profile needs zero-shot cloning. Non-cloning models (Piper) speak with their
        # own default voice, and the segment meta says so instead of failing.
        adapter = self.generation.models.ensure_loaded(model_id)
        caps = adapter.spec.capabilities
        voice = None
        voice_note = None
        use_voice = False
        if seg.get("voice_id"):
            voice = self.generation.voices.get(seg["voice_id"])
            use_voice = bool(caps.zero_shot_cloning)
            if not use_voice:
                voice_note = (
                    f"Voice profile '{voice['name']}' was not applied: {adapter.spec.name} does not "
                    "support zero-shot voice cloning. The model's default voice was used."
                )
        else:
            # No voice profile: speak with the model's default voice. The timing
            # record says so, so a default voice is never mistaken for a clone.
            voice_note = "No voice profile is assigned. The model's default voice was used."
        trim_pref = True
        try:
            row_pref = self.db.query_one("SELECT value FROM settings WHERE key = 'prefs'")
            if row_pref:
                import json

                prefs = json.loads(row_pref["value"]) if isinstance(row_pref["value"], str) else row_pref["value"]
                gen_prefs = (prefs or {}).get("generation") or {}
                if "trim_silence" in gen_prefs:
                    trim_pref = bool(gen_prefs["trim_silence"])
        except Exception:  # noqa: BLE001
            trim_pref = True
        req = SpeechRequest(
            text=text,
            model_id=adapter.spec.id,
            voice_id=seg["voice_id"] if use_voice else None,
            language=job_row.get("target_language") or (voice.get("language") if voice else None) or "en",
            emotion=seg.get("emotion") or "neutral",
            instruction=seg.get("instruction") or None,
            auto_master=False,
            trim_silence=trim_pref,
            source="dubbing",
        )
        self.db.update("dubbing_segments", segment_id, {"status": "generating"})
        try:
            result = self.generation.synthesize(req, ctx)
        except Exception:
            self.db.update("dubbing_segments", segment_id, {"status": "failed"})
            raise
        target = float(seg["end"]) - float(seg["start"])
        source_dur = result["duration"]
        drift = round(source_dur - target, 3)
        tempo_applied = 1.0
        if auto_fit and target > 0.2 and source_dur > 0.1:
            ratio = source_dur / target
            if 0.75 <= ratio <= 1.35:
                asset = self.generation.get_asset(result["id"])
                src_path = self.generation.asset_path(asset)
                out_tmp = self.storage.dir("cache") / f".fit-{new_id('f')}.wav"
                try:
                    self._apply_tempo(src_path, out_tmp, ratio)
                    fitted = self.generation._register_asset(out_tmp, source="dubbing", meta={**asset["meta"], "auto_fit": True})
                    self.generation.delete_asset(result["id"])
                    result = fitted
                    tempo_applied = round(ratio, 3)
                    source_dur = fitted["duration"]
                    drift = round(source_dur - target, 3)
                finally:
                    out_tmp.unlink(missing_ok=True)
        meta = self._segment(segment_id).get("meta") or {}
        meta["timing"] = {
            "target_duration": round(target, 3),
            "generated_duration": round(source_dur, 3),
            "drift": drift,
            "tempo": tempo_applied,
            "on_sync": abs(drift) <= 0.25,
            "voice_applied": use_voice,
            "truncated_warning": bool(result.get("truncated_warning")),
        }
        if result.get("warnings"):
            meta["timing"]["warnings"] = list(result["warnings"])
        if voice_note:
            meta["timing"]["voice_note"] = voice_note
        self.db.update(
            "dubbing_segments",
            segment_id,
            {
                "audio_asset_id": result["id"],
                "generated_duration": round(source_dur, 3),
                "status": "ready",
                "meta": meta,
            },
        )
        return self._segment(segment_id)

    def generate_all(self, dubbing_id: str, model_id: str | None = None, auto_fit: bool = False) -> dict[str, Any]:
        self._row(dubbing_id)
        segments = self.segments(dubbing_id)
        if not segments:
            raise ValidationError("No segments to generate.")
        self._set(dubbing_id, status="generating", current_step="generate")

        def runner(ctx: JobContext) -> dict[str, Any]:
            done, errors = [], []
            for idx, seg in enumerate(segments):
                if ctx.cancelled:
                    from ..errors import JobCancelledError

                    raise JobCancelledError("Cancelled.")
                ctx.progress(100.0 * idx / len(segments), f"Segment {idx + 1} of {len(segments)}")
                try:
                    updated = self.generate_segment(seg["id"], model_id=model_id, auto_fit=auto_fit, ctx=None)
                    done.append({"segment_id": seg["id"], "asset_id": updated.get("audio_asset_id"), "timing": updated.get("meta", {}).get("timing")})
                except Exception as exc:  # noqa: BLE001
                    errors.append({"segment_id": seg["id"], "error": str(exc)})
            status = "generated" if not errors else ("partially_generated" if done else "error")
            self._set(dubbing_id, status=status, current_step="generate", error=None if not errors else {"code": "partial_failure", "message": f"{len(errors)} segment(s) failed"})
            return {"generated": done, "errors": errors, "dubbing_id": dubbing_id}

        return self.jobs.create("dubbing_generate", {"dubbing_id": dubbing_id, "model_id": model_id, "auto_fit": auto_fit}, runner)

    def mix(self, dubbing_id: str, *, original_gain_db: float = -12.0, dialogue_gain_db: float = 0.0, target_sr: int = 48000) -> Path:
        """Build the mixed soundtrack: timed dubbed dialogue over ducked original audio.

        Sizes the dialogue timeline to fit every generated segment without
        silently cropping audio past ``media.duration``. Records overrun and
        segment-overlap diagnostics in job metadata (``meta.last_mix``).
        """
        row = self._row(dubbing_id)
        segments = [s for s in self.segments(dubbing_id) if s.get("audio_asset_id")]
        if not segments:
            raise ValidationError("No generated dialogue segments to mix yet.")
        media_duration = float(row["meta"].get("media", {}).get("duration") or 0.0)
        gain_lin = 10 ** (dialogue_gain_db / 20)
        loaded: list[tuple[dict[str, Any], int, np.ndarray]] = []
        for seg in segments:
            asset = self.generation.get_asset(seg["audio_asset_id"])
            path = self.generation.asset_path(asset)
            if not path.exists():
                continue
            data, _sr = wav.load_audio(path, target_sr=target_sr)
            mono = wav.to_mono(data)
            offset = max(0, int(round(float(seg["start"]) * target_sr)))
            loaded.append((seg, offset, mono))
        if not loaded:
            raise ValidationError("Generated audio files for this dubbing job are missing.")

        loaded.sort(key=lambda item: item[1])
        base_len = int(round(max(media_duration, 1.0) * target_sr))
        max_end = max(offset + len(mono) for _, offset, mono in loaded)
        required_len = max(base_len, max_end)
        overrun_ms = 0.0
        if media_duration > 0 and max_end > int(round(media_duration * target_sr)):
            overrun_ms = round((max_end - int(round(media_duration * target_sr))) * 1000.0 / target_sr, 1)
            log.warning(
                "Dubbing %s soundtrack extends %.1f ms past source media duration (%.3f s); preserving full audio",
                dubbing_id,
                overrun_ms,
                media_duration,
            )

        overlaps: list[dict[str, Any]] = []
        prev_seg: dict[str, Any] | None = None
        prev_end = 0
        for seg, offset, mono in loaded:
            if prev_seg is not None and offset < prev_end:
                overlap_ms = round((prev_end - offset) * 1000.0 / target_sr, 1)
                overlaps.append(
                    {
                        "previous_segment_id": prev_seg["id"],
                        "segment_id": seg["id"],
                        "overlap_ms": overlap_ms,
                    }
                )
                log.warning(
                    "Dubbing %s segment %s overlaps %s by %.1f ms",
                    dubbing_id,
                    prev_seg["id"],
                    seg["id"],
                    overlap_ms,
                )
            prev_seg = seg
            prev_end = max(prev_end, offset + len(mono))

        timeline = np.zeros(required_len, dtype=np.float32)
        for _seg, offset, mono in loaded:
            timeline[offset : offset + len(mono)] += mono * gain_lin

        work = self.workdir(dubbing_id)
        original_audio_path = work / "original_48k.wav"
        if original_gain_db is not None:
            try:
                ffmpeg.extract_audio(self.source_file(dubbing_id), original_audio_path, sample_rate=target_sr, channels=1)
                orig, _ = wav.load_audio(original_audio_path)
                orig = wav.to_mono(orig)
                n = max(len(timeline), len(orig))
                mixed = np.zeros(n, dtype=np.float32)
                mixed[: len(timeline)] += timeline
                mixed[: len(orig)] += orig * (10 ** (original_gain_db / 20))
            except Exception as exc:  # noqa: BLE001
                log.warning("Original audio mix failed, exporting dialogue only: %s", exc)
                mixed = timeline
        else:
            mixed = timeline
        peak = float(np.max(np.abs(mixed))) if mixed.size else 0.0
        if peak > 1.0:
            # Gentle peak protection prevents harsh clipping when overlapping segments sum above 0 dBFS.
            mixed = mixed * (0.98 / peak)
        out = work / "mix.wav"
        wav.save_audio(out, mixed, target_sr)
        job_meta = dict(row.get("meta") or {})
        job_meta["last_mix"] = {
            "duration": round(len(mixed) / float(target_sr), 3),
            "media_duration": round(media_duration, 3),
            "overrun_ms": overrun_ms,
            "overlaps": overlaps,
            "peak_before_limit": round(peak, 4),
            "sample_rate": target_sr,
        }
        self._set(dubbing_id, status="mixed", current_step="mix", meta=job_meta)
        return out

    # --- step 10: subtitles and export ------------------------------------
    def subtitles(self, dubbing_id: str, fmt: str = "srt", use_translation: bool = True) -> str:
        self._row(dubbing_id)
        return build_subtitles(self.segments(dubbing_id), fmt=fmt, use_translation=use_translation)

    def write_subtitles(self, dubbing_id: str, content: str, fmt: str = "srt") -> Path:
        self._row(dubbing_id)
        work = self.workdir(dubbing_id)
        path = work / f"subtitles.{fmt}"
        path.write_text(content, encoding="utf-8")
        return path

    def export(
        self,
        dubbing_id: str,
        *,
        original_gain_db: float = -12.0,
        include_subtitles: bool = True,
        audio_format: str = "wav",
        filename: str | None = None,
    ) -> dict[str, Any]:
        row = self._row(dubbing_id)
        work = self.workdir(dubbing_id)
        mix_path = self.mix(dubbing_id, original_gain_db=original_gain_db)
        refreshed = self._row(dubbing_id)
        last_mix = (refreshed.get("meta") or {}).get("last_mix") or {}
        has_video = bool(row["meta"].get("has_video", False))
        base = Path(filename).stem if filename else f"{row['title']}_dub_{row.get('target_language') or 'xx'}"
        out_dir = self.storage.dir("generated")
        if has_video:
            sub_path = None
            if include_subtitles:
                srt = work / "subtitles.srt"
                if not srt.exists():
                    srt.write_text(self.subtitles(dubbing_id, "srt"), encoding="utf-8")
                sub_path = srt
            tmp_video = work / f"{base}.mp4"
            ffmpeg.mux_video(self.source_file(dubbing_id), mix_path, tmp_video, subtitle=sub_path)
            asset = self.generation._register_asset(
                tmp_video,
                source="dubbing_export",
                meta={
                    "dubbing_id": dubbing_id,
                    "title": row["title"],
                    "target_language": row.get("target_language"),
                    "filename": f"{base}.mp4",
                    "has_video": True,
                    "audio_overrun_ms": last_mix.get("overrun_ms", 0.0),
                    "overlaps": last_mix.get("overlaps", []),
                },
            )
        else:
            fmt = audio_format.lower().lstrip(".")
            if fmt not in {"wav", "mp3", "flac"}:
                raise ValidationError(f"Unsupported audio format: {fmt}")
            out_tmp = work / f"{base}.{fmt}"
            ffmpeg.convert_audio(mix_path, out_tmp)
            asset = self.generation._register_asset(
                out_tmp,
                source="dubbing_export",
                meta={
                    "dubbing_id": dubbing_id,
                    "title": row["title"],
                    "target_language": row.get("target_language"),
                    "filename": f"{base}.{fmt}",
                    "has_video": False,
                },
            )
        self._set(dubbing_id, status="exported", current_step="export")
        return asset
