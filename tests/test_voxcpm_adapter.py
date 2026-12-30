"""Unit tests for the VoxCPM2 adapter seed handling, abrupt-end detector, and retry logic."""
from __future__ import annotations

from pathlib import Path
from types import SimpleNamespace

import numpy as np

from velora_core.model_adapters.base import SynthesisRequest
from velora_core.model_adapters.catalog import CATALOG_BY_ID
from velora_core.model_adapters.voxcpm import VoxCPMAdapter, ends_abruptly, tail_level_vs_speech

SR = 16000


def _tone(seconds: float, amplitude: float = 0.25, freq: float = 220.0) -> np.ndarray:
    t = np.arange(int(seconds * SR), dtype=np.float32) / SR
    return (amplitude * np.sin(2 * np.pi * freq * t)).astype(np.float32)


def _cut_clip(tail_amp: float = 0.25) -> np.ndarray:
    """Speech that stops abruptly without decaying to silence."""
    return np.concatenate([_tone(0.5), np.zeros(int(0.05 * SR), dtype=np.float32), _tone(0.04, amplitude=tail_amp)])


def _clean_clip() -> np.ndarray:
    """Speech that fades out naturally, then brief silence."""
    body = _tone(0.5)
    fade = _tone(0.1) * np.linspace(1.0, 0.0, int(0.1 * SR), dtype=np.float32)
    return np.concatenate([body, fade, np.zeros(int(0.05 * SR), dtype=np.float32)])


def _soft_end_clip() -> np.ndarray:
    """Speech whose final 60 ms drops naturally to a quarter of body level."""
    return np.concatenate([_tone(0.5), _tone(0.06, amplitude=0.25 / 4)])


class _FakeVoxModel:
    def __init__(self, outputs: list[np.ndarray]):
        self._outputs = list(outputs)
        self.calls: list[dict] = []
        self.tts_model = SimpleNamespace(sample_rate=SR)

    def generate(self, **kwargs):
        self.calls.append(kwargs)
        return self._outputs.pop(0) if len(self._outputs) > 1 else self._outputs[0]


def _adapter(outputs: list[np.ndarray]) -> tuple[VoxCPMAdapter, _FakeVoxModel]:
    adapter = VoxCPMAdapter(CATALOG_BY_ID["voxcpm2"], model_dir=Path("unused-model-dir"))
    fake = _FakeVoxModel(outputs)
    adapter._model = fake
    adapter._loaded = True
    return adapter, fake


def test_detector_flags_abrupt_end() -> None:
    clip = _cut_clip()
    assert ends_abruptly(clip, SR) is True
    level = tail_level_vs_speech(clip, SR)
    assert level is not None and level > -6.0


def test_detector_accepts_faded_and_soft_ends() -> None:
    assert ends_abruptly(_clean_clip(), SR) is False
    assert ends_abruptly(_soft_end_clip(), SR) is False


def test_detector_handles_empty_and_silent_audio() -> None:
    assert tail_level_vs_speech(np.zeros(0, dtype=np.float32), SR) is None
    assert tail_level_vs_speech(np.zeros(SR, dtype=np.float32), SR) is None
    assert ends_abruptly(np.zeros(SR, dtype=np.float32), SR) is False


def test_seed_is_not_passed_to_voxcpm_generate(monkeypatch) -> None:
    import sys

    seeded: list[int] = []
    cuda_seeded: list[int] = []
    fake_torch = SimpleNamespace(
        manual_seed=lambda s: seeded.append(s),
        cuda=SimpleNamespace(is_available=lambda: True, manual_seed_all=lambda s: cuda_seeded.append(s)),
    )
    monkeypatch.setitem(sys.modules, "torch", fake_torch)
    adapter, fake = _adapter([_clean_clip()])
    result = adapter.synthesize(SynthesisRequest(text="Hello there.", language="en", seed=7))
    assert "seed" not in fake.calls[0]
    assert seeded == [7]
    assert cuda_seeded == [7]
    assert fake.calls[0]["text"] == "Hello there."
    assert result.meta["truncated_warning"] is False


def test_retry_after_cut_off_returns_clean_take() -> None:
    adapter, fake = _adapter([_cut_clip(), _clean_clip()])
    result = adapter.synthesize(SynthesisRequest(text="Hello there.", language="en", seed=42))
    assert len(fake.calls) == 2
    assert result.meta["attempts"] == 2
    assert result.meta["truncated_warning"] is False
    assert ends_abruptly(result.samples, result.sample_rate) is False


def test_clean_first_take_is_not_retried() -> None:
    adapter, fake = _adapter([_clean_clip(), _clean_clip()])
    result = adapter.synthesize(SynthesisRequest(text="Hello there.", language="en"))
    assert len(fake.calls) == 1
    assert result.meta["attempts"] == 1
    assert result.meta["truncated_warning"] is False


def test_retry_exhaustion_returns_least_abrupt_take_and_warns() -> None:
    worst = _cut_clip(tail_amp=0.35)
    least_bad = _cut_clip(tail_amp=0.14)  # still > -6 dB vs speech, lower than worst/other
    middle = _cut_clip(tail_amp=0.25)
    assert ends_abruptly(worst, SR)
    assert ends_abruptly(least_bad, SR)
    assert ends_abruptly(middle, SR)
    adapter, fake = _adapter([worst, least_bad, middle])
    result = adapter.synthesize(SynthesisRequest(text="Hello there.", language="en"))
    assert len(fake.calls) == 3
    assert result.meta["attempts"] == 3
    assert result.meta["truncated_warning"] is True
    assert "tail_vs_speech_db" in result.meta
    assert np.array_equal(result.samples, least_bad)
