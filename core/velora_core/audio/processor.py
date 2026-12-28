"""Audio processing operations: trim, normalize, silence removal, stitch, mix."""
from __future__ import annotations

from typing import Iterable

import numpy as np

from .spectrum import peak_db, rms_db


def trim(samples: np.ndarray, sample_rate: int, start_s: float = 0.0, end_s: float | None = None) -> np.ndarray:
    start = max(0, int(start_s * sample_rate))
    end = len(samples) if end_s is None else min(len(samples), int(end_s * sample_rate))
    if end <= start:
        raise ValueError("Trim range is empty.")
    return samples[start:end].copy()


def normalize(samples: np.ndarray, target_db: float = -1.0) -> np.ndarray:
    """Peak-normalize to ``target_db`` dBFS (default -1 dB true-peak safe)."""
    peak = float(np.max(np.abs(samples))) if samples.size else 0.0
    if peak <= 0:
        return samples
    gain = (10 ** (target_db / 20)) / peak
    return (samples * gain).astype(np.float32)


def gain(samples: np.ndarray, gain_db: float) -> np.ndarray:
    return (samples * (10 ** (gain_db / 20))).astype(np.float32)


def remove_silence(
    samples: np.ndarray,
    sample_rate: int,
    threshold_db: float = -44.0,
    min_silence_s: float = 0.25,
    pad_s: float = 0.04,
) -> tuple[np.ndarray, int]:
    """Remove silent regions longer than ``min_silence_s``.

    Returns (processed samples, number of removed gaps).
    """
    if samples.size == 0:
        return samples, 0
    mono = samples if samples.ndim == 1 else np.abs(samples).max(axis=1)
    frame = max(1, int(sample_rate * 0.01))
    usable = (len(mono) // frame) * frame
    if usable == 0:
        return samples, 0
    frames = mono[:usable].reshape(-1, frame)
    level = 20 * np.log10(np.maximum(np.abs(frames).max(axis=1), 1e-9))
    silent = level < threshold_db
    min_frames = max(1, int(min_silence_s / 0.01))
    pad = int(pad_s * sample_rate)
    # Build a keep-mask that cuts only silent runs longer than the threshold.
    keep_mask = np.ones(len(samples), dtype=bool)
    gaps = 0
    n = len(silent)
    i = 0
    while i < n:
        if silent[i]:
            j = i
            while j < n and silent[j]:
                j += 1
            if j - i >= min_frames:
                start = i * frame + pad
                end = j * frame - pad
                if end > start:
                    keep_mask[start:end] = False
                    gaps += 1
            i = j
        else:
            i += 1
    out = samples[keep_mask]
    return out, gaps


def fade(samples: np.ndarray, sample_rate: int, fade_in_s: float = 0.0, fade_out_s: float = 0.0) -> np.ndarray:
    out = samples.astype(np.float32).copy()
    n = len(out)
    nin = min(n, int(fade_in_s * sample_rate))
    nout = min(n, int(fade_out_s * sample_rate))
    if nin > 0:
        ramp = np.linspace(0.0, 1.0, nin, dtype=np.float32)
        if out.ndim == 2:
            ramp = ramp[:, None]
        out[:nin] *= ramp
    if nout > 0:
        ramp = np.linspace(1.0, 0.0, nout, dtype=np.float32)
        if out.ndim == 2:
            ramp = ramp[:, None]
        out[n - nout:] *= ramp
    return out


def stitch(clips: Iterable[np.ndarray], sample_rate: int, gap_ms: float = 0.0) -> np.ndarray:
    clips = [np.asarray(c, dtype=np.float32) for c in clips if c is not None and len(c) > 0]
    if not clips:
        return np.zeros(0, dtype=np.float32)
    target_channels = 2 if any(c.ndim == 2 and c.shape[1] == 2 for c in clips) else 1
    fixed: list[np.ndarray] = []
    for c in clips:
        if c.ndim == 1:
            c = c[:, None] if target_channels == 2 else c
            if target_channels == 2:
                c = np.repeat(c, 2, axis=1)
        elif c.shape[1] != target_channels:
            c = np.repeat(c[:, :1], target_channels, axis=1)
        fixed.append(c.astype(np.float32))
    gap = np.zeros((int(sample_rate * gap_ms / 1000), target_channels), dtype=np.float32) if gap_ms > 0 else None
    if target_channels == 1:
        gap = gap[:, 0] if gap is not None else None
        fixed = [c[:, 0] if c.ndim == 2 else c for c in fixed]
    parts: list[np.ndarray] = []
    for idx, clip in enumerate(fixed):
        if idx > 0 and gap is not None:
            parts.append(gap)
        parts.append(clip)
    return np.concatenate(parts)


def mix(
    base: np.ndarray,
    overlay: np.ndarray,
    sample_rate: int,
    overlay_gain_db: float = -12.0,
    base_gain_db: float = 0.0,
    start_s: float = 0.0,
) -> np.ndarray:
    """Mix overlay onto base at ``start_s`` (base drives length unless shorter)."""
    base = np.asarray(base, dtype=np.float32)
    overlay = np.asarray(overlay, dtype=np.float32)
    channels = 2 if (base.ndim == 2 and base.shape[1] == 2) or (overlay.ndim == 2 and overlay.shape[1] == 2) else 1
    base = _match_channels(base, channels)
    overlay = _match_channels(overlay, channels)
    length = max(len(base), int(start_s * sample_rate) + len(overlay))
    out = np.zeros((length, channels), dtype=np.float32) if channels == 2 else np.zeros(length, dtype=np.float32)
    out[: len(base)] += base * (10 ** (base_gain_db / 20))
    offset = max(0, int(start_s * sample_rate))
    end = min(length, offset + len(overlay))
    if end > offset:
        out[offset:end] += overlay[: end - offset] * (10 ** (overlay_gain_db / 20))
    return np.clip(out, -1.0, 1.0)


def _match_channels(samples: np.ndarray, channels: int) -> np.ndarray:
    if channels == 1:
        return samples.mean(axis=1).astype(np.float32) if samples.ndim == 2 else samples
    if samples.ndim == 1:
        return np.stack([samples, samples], axis=1)
    if samples.shape[1] == 1:
        return np.repeat(samples, 2, axis=1)
    return samples


def level_report(samples: np.ndarray) -> dict[str, float]:
    return {"rms_db": round(rms_db(samples), 2), "peak_db": round(peak_db(samples), 2)}
