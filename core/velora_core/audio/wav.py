"""WAV / audio file loading and saving through soundfile."""
from __future__ import annotations

import tempfile
from pathlib import Path

import numpy as np
import soundfile as sf

from ..errors import AudioProcessingError


def load_audio(path: str | Path, target_sr: int | None = None) -> tuple[np.ndarray, int]:
    """Load an audio file as float32. Returns (samples, sample_rate).

    Mono is returned as 1-D array, multi-channel as (frames, channels).
    If ``target_sr`` is given and differs, the audio is converted with FFmpeg
    inside a unique temp file in the OS temp directory (never next to the
    source asset, avoiding concurrent clobbering in ``generated/``).
    """
    path = Path(path)
    if not path.exists():
        raise AudioProcessingError(f"Audio file not found: {path.name}")
    try:
        info = sf.info(str(path))
    except Exception as exc:  # noqa: BLE001
        raise AudioProcessingError(f"Cannot read audio file {path.name}: {exc}") from exc
    if target_sr and info.samplerate != target_sr:
        from .ffmpeg import convert_audio

        fd, tmp_name = tempfile.mkstemp(prefix="velora_rs_", suffix=".wav")
        import os

        os.close(fd)
        tmp = Path(tmp_name)
        try:
            convert_audio(path, tmp, sample_rate=target_sr, channels=info.channels)
            data, sr = sf.read(str(tmp), dtype="float32", always_2d=False)
        finally:
            tmp.unlink(missing_ok=True)
        return np.asarray(data, dtype=np.float32), sr
    data, sr = sf.read(str(path), dtype="float32", always_2d=False)
    return np.asarray(data, dtype=np.float32), int(sr)


def save_audio(path: str | Path, samples: np.ndarray, sample_rate: int, subtype: str | None = None) -> Path:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    data = np.asarray(samples, dtype=np.float32)
    if data.ndim > 1 and data.shape[1] == 1:
        data = data[:, 0]
    data = np.clip(data, -1.0, 1.0)
    fmt = path.suffix.lower().lstrip(".") or "wav"
    if fmt == "wav" and subtype is None:
        subtype = "PCM_16"
    try:
        sf.write(str(path), data, int(sample_rate), format=fmt.upper() if fmt != "wav" else "WAV", subtype=subtype)
    except Exception as exc:  # noqa: BLE001
        raise AudioProcessingError(f"Cannot write audio file {path.name}: {exc}") from exc
    return path


def to_mono(samples: np.ndarray) -> np.ndarray:
    if samples.ndim == 1:
        return samples
    return samples.mean(axis=1).astype(np.float32)
