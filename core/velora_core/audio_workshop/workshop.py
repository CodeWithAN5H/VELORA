"""Audio Workshop: import, analyze, trim, silence removal, normalize, stitch, convert."""
from __future__ import annotations

import shutil
from pathlib import Path
from typing import Any

import numpy as np

from ..audio import ffmpeg, processor, spectrum, wav
from ..config import StorageManager
from ..errors import NotFoundError, ValidationError
from ..generation.service import GenerationService
from ..storage.db import Database, new_id
from ..storage.paths import ALLOWED_AUDIO_EXT, safe_filename, validate_extension


def detect_silence_gaps(
    samples: np.ndarray, sample_rate: int, threshold_db: float = -44.0, min_silence_ms: float = 250.0
) -> list[dict[str, float]]:
    mono = wav.to_mono(samples)
    frame = max(1, int(sample_rate * 0.01))
    usable = (len(mono) // frame) * frame
    if usable == 0:
        return []
    frames = mono[:usable].reshape(-1, frame)
    level = 20 * np.log10(np.maximum(np.abs(frames).max(axis=1), 1e-9))
    silent = level < threshold_db
    min_frames = max(1, int(min_silence_ms / 1000 / 0.01))
    gaps: list[dict[str, float]] = []
    i, n = 0, len(silent)
    while i < n:
        if silent[i]:
            j = i
            while j < n and silent[j]:
                j += 1
            if j - i >= min_frames:
                gaps.append({"start": round(i * 0.01, 2), "end": round(j * 0.01, 2)})
            i = j
        else:
            i += 1
    return gaps


class AudioWorkshop:
    def __init__(self, db: Database, storage: StorageManager, generation: GenerationService):
        self.db = db
        self.storage = storage
        self.generation = generation

    def import_audio(self, filename: str, data: bytes) -> dict[str, Any]:
        if not data:
            raise ValidationError("Uploaded file is empty.")
        safe = safe_filename(filename)
        ext = validate_extension(safe, ALLOWED_AUDIO_EXT)
        tmp = self.storage.dir("cache") / f".ws-{new_id('w')}{ext}"
        tmp.write_bytes(data)
        try:
            asset = self.generation._register_asset(tmp, source="workshop", meta={"original_filename": safe})
        except Exception:
            tmp.unlink(missing_ok=True)
            raise
        return self.details(asset["id"])

    def _load(self, asset_id: str) -> tuple[dict[str, Any], np.ndarray, int]:
        asset = self.generation.get_asset(asset_id)
        path = self.generation.asset_path(asset)
        if not path.exists():
            raise NotFoundError("Audio file is missing from storage.")
        samples, sr = wav.load_audio(path)
        return asset, samples, sr

    def details(self, asset_id: str, buckets: int = 140, silence_threshold_db: float = -44.0) -> dict[str, Any]:
        asset, samples, sr = self._load(asset_id)
        mono = wav.to_mono(samples)
        return {
            "asset": asset,
            "waveform": spectrum.waveform_peaks(mono, buckets),
            "metrics": {
                "duration": round(len(mono) / float(sr), 3),
                "sample_rate": sr,
                "channels": 1 if samples.ndim == 1 else int(samples.shape[1]),
                "peak_db": round(spectrum.peak_db(mono), 2),
                "rms_db": round(spectrum.rms_db(mono), 2),
                "lufs": spectrum.estimate_lufs(mono),
                "clipping_pct": spectrum.clipping_percent(samples),
                "silence_gaps": detect_silence_gaps(mono, sr, threshold_db=silence_threshold_db),
            },
        }

    def process(
        self,
        asset_id: str,
        *,
        trim_start: float | None = None,
        trim_end: float | None = None,
        remove_silence: bool = False,
        silence_threshold_db: float = -44.0,
        min_silence_ms: float = 250.0,
        target_lufs: float | None = None,
        normalize_peak_db: float | None = None,
        fade_in_ms: float = 0.0,
        fade_out_ms: float = 0.0,
        output_format: str = "wav",
        sample_rate: int | None = None,
        channels: int | None = None,
        filename: str | None = None,
    ) -> dict[str, Any]:
        asset, samples, sr = self._load(asset_id)
        # Preserve stereo channels when the user selects "Keep source" (channels=None).
        data = wav.to_mono(samples) if channels == 1 else np.asarray(samples, dtype=np.float32).copy()
        if trim_start is not None or trim_end is not None:
            start = 0.0 if trim_start is None else max(0.0, trim_start)
            end = None if trim_end is None else trim_end
            if end is not None and end <= start:
                raise ValidationError("Trim end must be greater than trim start.")
            data = processor.trim(data, sr, start, end)
        removed_gaps = 0
        if remove_silence:
            data, removed_gaps = processor.remove_silence(data, sr, threshold_db=silence_threshold_db, min_silence_s=min_silence_ms / 1000)
        if fade_in_ms > 0 or fade_out_ms > 0:
            data = processor.fade(data, sr, fade_in_ms / 1000, fade_out_ms / 1000)
        if normalize_peak_db is not None:
            data = processor.normalize(data, target_db=float(normalize_peak_db))
        work = self.storage.dir("cache") / f".wsproc-{new_id('p')}.wav"
        wav.save_audio(work, data, sr)
        try:
            if target_lufs is not None:
                if not ffmpeg.ffmpeg_available():
                    raise ValidationError("EBU R128 loudness normalization needs FFmpeg on PATH.")
                norm = self.storage.dir("cache") / f".wsnorm-{new_id('p')}.wav"
                try:
                    ffmpeg.loudnorm(work, norm, target_lufs=float(target_lufs))
                except Exception:
                    norm.unlink(missing_ok=True)
                    raise
                work.unlink(missing_ok=True)
                work = norm
            fmt = output_format.lower().lstrip(".")
            if fmt != "wav" or sample_rate or channels:
                out = self.storage.dir("cache") / f".wsout-{new_id('p')}.{fmt}"
                ffmpeg.convert_audio(work, out, sample_rate=sample_rate, channels=channels)
                work.unlink(missing_ok=True)
                work = out
            if filename:
                named = work.with_name(safe_filename(filename))
                if not named.name.lower().endswith(f".{fmt}"):
                    named = named.with_name(f"{named.stem}.{fmt}")
                work.replace(named)
                work = named
            processed = self.generation._register_asset(
                work,
                source="workshop",
                meta={
                    "source_asset": asset_id,
                    "operations": {
                        "trim_start": trim_start,
                        "trim_end": trim_end,
                        "remove_silence": remove_silence,
                        "removed_gaps": removed_gaps,
                        "target_lufs": target_lufs,
                        "normalize_peak_db": normalize_peak_db,
                        "fade_in_ms": fade_in_ms,
                        "fade_out_ms": fade_out_ms,
                        "output_format": fmt,
                    },
                },
            )
        finally:
            if work.exists():
                work.unlink(missing_ok=True)
        return self.details(processed["id"])

    def stitch(self, asset_ids: list[str], *, gap_ms: float = 0.0, output_format: str = "wav", filename: str | None = None) -> dict[str, Any]:
        if len(asset_ids) < 2:
            raise ValidationError("Select at least two clips to stitch.")
        clips: list[np.ndarray] = []
        sr: int | None = None
        for aid in asset_ids:
            asset, samples, rate = self._load(aid)
            mono = wav.to_mono(samples)
            if sr is None:
                sr = rate
            elif rate != sr:
                tmp = self.storage.dir("cache") / f".wsst-{new_id('s')}.wav"
                try:
                    ffmpeg.convert_audio(self.generation.asset_path(asset), tmp, sample_rate=sr, channels=1)
                    mono, _ = wav.load_audio(tmp)
                finally:
                    tmp.unlink(missing_ok=True)
            clips.append(mono)
        assert sr is not None
        stitched = processor.stitch(clips, sr, gap_ms=gap_ms)
        work = self.storage.dir("cache") / f".wsstitch-{new_id('s')}.wav"
        wav.save_audio(work, stitched, sr)
        fmt = output_format.lower().lstrip(".")
        if fmt != "wav":
            converted = work.with_suffix(f".{fmt}")
            ffmpeg.convert_audio(work, converted)
            work.unlink(missing_ok=True)
            work = converted
        if filename:
            named = work.with_name(safe_filename(filename))
            if not named.name.lower().endswith(f".{fmt}"):
                named = named.with_name(f"{named.stem}.{fmt}")
            work.replace(named)
            work = named
        asset = self.generation._register_asset(work, source="workshop", meta={"stitched_from": asset_ids, "gap_ms": gap_ms})
        return self.details(asset["id"])

    def batch_process(self, asset_ids: list[str], options: dict[str, Any]) -> list[dict[str, Any]]:
        if not asset_ids:
            raise ValidationError("Select at least one clip for batch processing.")
        results: list[dict[str, Any]] = []
        for aid in asset_ids:
            try:
                results.append({"asset_id": aid, "ok": True, "result": self.process(aid, **options)})
            except Exception as exc:  # noqa: BLE001
                results.append({"asset_id": aid, "ok": False, "error": str(exc)})
        return results
