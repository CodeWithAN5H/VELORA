"""Voice library: import reference audio, validate it, and manage reusable voice profiles."""
from __future__ import annotations

import logging
import shutil
from pathlib import Path
from typing import Any

import numpy as np

from ..audio import ffmpeg, spectrum, wav
from ..config import StorageManager
from ..errors import NotFoundError, ValidationError
from ..storage.db import Database, new_id, utcnow
from ..storage.paths import ALLOWED_AUDIO_EXT, ensure_within, safe_filename, validate_extension

log = logging.getLogger("velora.voices")

VALID_KINDS = {"reference", "cloned", "trained"}
MIN_CLONE_SECONDS = 3.0
IDEAL_MIN_SECONDS = 10.0
IDEAL_MAX_SECONDS = 60.0
MIN_SNR_DB = 18.0


def analyze_audio(path: Path) -> dict[str, Any]:
    """Measure duration, sample rate, SNR, loudness and clipping for a voice reference."""
    samples, sr = wav.load_audio(path, target_sr=24000)
    mono = wav.to_mono(samples)
    duration = round(len(mono) / float(sr), 2)
    return {
        "duration": duration,
        "sample_rate": sr,
        "channels": 1 if samples.ndim == 1 else int(samples.shape[1]),
        "snr_db": spectrum.estimate_snr_db(mono, sr),
        "loudness_lufs": spectrum.estimate_lufs(mono),
        "clipping_pct": spectrum.clipping_percent(samples),
        "peak_db": round(spectrum.peak_db(mono), 1),
    }


def validate_reference(metrics: dict[str, Any]) -> tuple[str, str, list[str]]:
    """Return (status, message, warnings). Status is 'verified' or 'needs_review'."""
    warnings: list[str] = []
    if metrics["duration"] < MIN_CLONE_SECONDS:
        warnings.append(f"Reference is {metrics['duration']} s. Use at least {MIN_CLONE_SECONDS:.0f} s of speech.")
    elif metrics["duration"] < IDEAL_MIN_SECONDS:
        warnings.append(f"Reference is {metrics['duration']} s. 10–30 s of clean speech gives the best cloning.")
    if metrics["duration"] > IDEAL_MAX_SECONDS:
        warnings.append(f"Reference is {metrics['duration']} s. Longer clips slow cloning; 10–30 s is ideal.")
    if metrics["snr_db"] and metrics["snr_db"] < MIN_SNR_DB:
        warnings.append(f"Signal-to-noise ratio is {metrics['snr_db']} dB. Use a quieter recording.")
    if metrics["clipping_pct"] > 1.0:
        warnings.append(f"Audio clipping detected ({metrics['clipping_pct']}% of samples). Lower the input gain.")
    if warnings:
        return "needs_review", " ".join(warnings), warnings
    return "verified", "Reference passed duration, noise and clipping checks.", []


class VoiceManager:
    def __init__(self, db: Database, storage: StorageManager):
        self.db = db
        self.storage = storage

    # --- persistence helpers -------------------------------------------------
    def _resolve(self, rel_path: str | None) -> Path | None:
        if not rel_path:
            return None
        return ensure_within(self.storage.dir("voices") / rel_path, self.storage.dir("voices"))

    def reference_file(self, voice_id: str) -> Path | None:
        voice = self.get(voice_id)
        return self._resolve(voice.get("reference_path"))

    def _row(self, row: dict[str, Any]) -> dict[str, Any]:
        import json

        row = dict(row)
        tags = row.get("tags", "[]")
        if isinstance(tags, str):
            try:
                row["tags"] = json.loads(tags)
            except ValueError:
                row["tags"] = []
        row["has_reference"] = bool(row.get("reference_path"))
        return row

    # --- CRUD ---------------------------------------------------------------
    def list(self, kind: str | None = None, query: str | None = None) -> list[dict[str, Any]]:
        sql = "SELECT * FROM voices WHERE 1=1"
        params: list[Any] = []
        if kind:
            sql += " AND kind = ?"
            params.append(kind)
        if query:
            sql += " AND (name LIKE ? OR description LIKE ? OR language LIKE ?)"
            like = f"%{query}%"
            params += [like, like, like]
        sql += " ORDER BY updated_at DESC"
        return [self._row(r) for r in self.db.query(sql, tuple(params))]

    def get(self, voice_id: str) -> dict[str, Any]:
        row = self.db.query_one("SELECT * FROM voices WHERE id = ?", (voice_id,))
        if not row:
            raise NotFoundError(f"Voice not found: {voice_id}")
        return self._row(row)

    def create_from_bytes(
        self,
        *,
        filename: str,
        data: bytes,
        name: str,
        kind: str = "cloned",
        language: str = "en",
        description: str = "",
        tags: list[str] | None = None,
        model_id: str | None = None,
    ) -> dict[str, Any]:
        if not data:
            raise ValidationError("Uploaded file is empty.")
        if len(data) > 200 * 1024 * 1024:
            raise ValidationError("Reference audio is larger than the 200 MB limit.")
        safe_name = safe_filename(filename)
        ext = validate_extension(safe_name, ALLOWED_AUDIO_EXT)
        voice_id = new_id("voice")
        folder = self.storage.dir("voices") / voice_id
        folder.mkdir(parents=True, exist_ok=True)
        original = folder / f"reference{ext}"
        original.write_bytes(data)
        try:
            metrics = analyze_audio(original)
        except Exception as exc:  # noqa: BLE001
            shutil.rmtree(folder, ignore_errors=True)
            raise ValidationError(f"Could not read uploaded audio: {exc}") from exc
        if metrics["duration"] <= 0.2:
            shutil.rmtree(folder, ignore_errors=True)
            raise ValidationError("Audio is too short to use as a reference.")
        status, message, _warnings = validate_reference(metrics)
        if kind not in VALID_KINDS:
            kind = "cloned"
        now = utcnow()
        row = {
            "id": voice_id,
            "name": name.strip() or Path(safe_name).stem,
            "kind": kind,
            "language": language or "en",
            "description": description.strip(),
            "reference_path": f"{voice_id}/{original.name}",
            "reference_duration": metrics["duration"],
            "sample_rate": metrics["sample_rate"],
            "snr_db": metrics["snr_db"],
            "loudness_lufs": metrics["loudness_lufs"],
            "clipping_pct": metrics["clipping_pct"],
            "validation_status": status,
            "validation_message": message,
            "model_id": model_id,
            "tags": tags or [],
            "created_at": now,
            "updated_at": now,
        }
        self.db.insert("voices", row)
        self.db.insert(
            "voice_references",
            {
                "id": new_id("vref"),
                "voice_id": voice_id,
                "path": row["reference_path"],
                "duration": metrics["duration"],
                "sample_rate": metrics["sample_rate"],
                "created_at": now,
            },
        )
        return self.get(voice_id)

    def create_from_path(self, path: str | Path, **kwargs: Any) -> dict[str, Any]:
        path = Path(path)
        if not path.exists():
            raise ValidationError(f"Audio file not found: {path.name}")
        return self.create_from_bytes(filename=path.name, data=path.read_bytes(), **kwargs)

    def add_reference(self, voice_id: str, filename: str, data: bytes) -> dict[str, Any]:
        voice = self.get(voice_id)
        safe_name = safe_filename(filename)
        ext = validate_extension(safe_name, ALLOWED_AUDIO_EXT)
        ref_id = new_id("vref")
        folder = self.storage.dir("voices") / voice_id
        folder.mkdir(parents=True, exist_ok=True)
        target = folder / f"ref_{ref_id}{ext}"
        target.write_bytes(data)
        metrics = analyze_audio(target)
        self.db.insert(
            "voice_references",
            {
                "id": ref_id,
                "voice_id": voice_id,
                "path": f"{voice_id}/{target.name}",
                "duration": metrics["duration"],
                "sample_rate": metrics["sample_rate"],
                "created_at": utcnow(),
            },
        )
        self.db.update(
            "voices",
            voice_id,
            {
                "reference_path": f"{voice_id}/{target.name}",
                "reference_duration": metrics["duration"],
                "sample_rate": metrics["sample_rate"],
                "snr_db": metrics["snr_db"],
                "loudness_lufs": metrics["loudness_lufs"],
                "clipping_pct": metrics["clipping_pct"],
                "updated_at": utcnow(),
            },
        )
        return self.get(voice_id)

    def list_references(self, voice_id: str) -> list[dict[str, Any]]:
        self.get(voice_id)
        return self.db.query("SELECT * FROM voice_references WHERE voice_id = ? ORDER BY created_at", (voice_id,))

    def update(self, voice_id: str, **fields: Any) -> dict[str, Any]:
        self.get(voice_id)
        allowed = {"name", "kind", "language", "description", "tags", "model_id"}
        data = {k: v for k, v in fields.items() if k in allowed and v is not None}
        if "kind" in data and data["kind"] not in VALID_KINDS:
            raise ValidationError(f"Invalid voice kind: {data['kind']}")
        data["updated_at"] = utcnow()
        self.db.update("voices", voice_id, data)
        return self.get(voice_id)

    def delete(self, voice_id: str) -> None:
        self.get(voice_id)
        self.db.delete("voices", voice_id)
        shutil.rmtree(self.storage.dir("voices") / voice_id, ignore_errors=True)

    # --- audio helpers ------------------------------------------------------
    def reference_waveform(self, voice_id: str, buckets: int = 120) -> list[float]:
        path = self.reference_file(voice_id)
        if not path or not path.exists():
            return [0.0] * buckets
        samples, _sr = wav.load_audio(path)
        return spectrum.waveform_peaks(wav.to_mono(samples), buckets)

    def reference_peaks_path(self, voice_id: str) -> Path | None:
        return self.reference_file(voice_id)
