"""Lightweight audio analysis helpers (pure numpy + soundfile)."""
from __future__ import annotations

import math

import numpy as np


def rms_db(samples: np.ndarray) -> float:
    if samples.size == 0:
        return -120.0
    rms = float(np.sqrt(np.mean(np.square(samples.astype(np.float64)))))
    return 20 * math.log10(max(rms, 1e-9))


def peak_db(samples: np.ndarray) -> float:
    if samples.size == 0:
        return -120.0
    return 20 * math.log10(max(float(np.max(np.abs(samples))), 1e-9))


def estimate_snr_db(samples: np.ndarray, sample_rate: int) -> float:
    """Estimate SNR from the gap between speech frames and the quietest frames."""
    if samples.size == 0:
        return 0.0
    mono = samples if samples.ndim == 1 else samples.mean(axis=1)
    frame = max(1, int(sample_rate * 0.05))
    usable = (len(mono) // frame) * frame
    if usable < frame * 4:
        return 0.0
    energy = np.sqrt(np.mean(np.square(mono[:usable].reshape(-1, frame).astype(np.float64)), axis=1) + 1e-12)
    speech = np.percentile(energy, 90)
    noise = max(float(np.percentile(energy, 10)), 1e-6)
    return round(20 * math.log10(max(speech / noise, 1e-6)), 1)


def estimate_lufs(samples: np.ndarray) -> float:
    """Approximate integrated loudness for a K-weighted-ish RMS measurement."""
    if samples.size == 0:
        return -70.0
    rms = float(np.sqrt(np.mean(np.square(samples.astype(np.float64)))))
    if rms <= 0:
        return -70.0
    # RMS dBFS on speech sits roughly 3 dB below LUFS for typical programme material.
    return round(20 * math.log10(max(rms, 1e-9)) - 0.691, 1)


def clipping_percent(samples: np.ndarray, threshold: float = 0.999) -> float:
    if samples.size == 0:
        return 0.0
    clipped = np.sum(np.abs(samples) >= threshold)
    return round(float(clipped) / samples.size * 100, 3)


def waveform_peaks(samples: np.ndarray, buckets: int = 120) -> list[float]:
    """Return normalized peak amplitudes per bucket for UI waveform drawing."""
    if samples.size == 0:
        return [0.0] * buckets
    mono = samples if samples.ndim == 1 else np.abs(samples).max(axis=1)
    mono = np.abs(mono.astype(np.float32))
    chunks = np.array_split(mono, buckets)
    peaks = [float(np.max(c)) if c.size else 0.0 for c in chunks]
    top = max(peaks) if peaks else 0.0
    if top <= 0:
        return [0.0] * buckets
    return [round(min(1.0, p / top), 4) for p in peaks]
