"""Unit tests for the VoxCPM2 adapter cut-off detector and retry logic (no model weights needed)."""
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


def _cut_clip() -> np.ndarray:
    """Speech that stops at full level with no fade-out."""
    return np.concatenate([_tone(0.5), np.zeros(int(0.05 * SR), dtype=np.float32), _tone(0.04)])


def _clean_clip() -> np.ndarray:
    """Speech that fades out, then a little silence."""
    body = _tone(0.5)
    fade = _tone(0.1)
    fade = fade * np.linspace(1.0, 0.0, len(fade), dtype=np.float32)
    return np.concatenate([body, fade, np.zeros(int(0.05 * SR), dtype=np.float32)])


def _soft_end_clip() -> np.ndarray:
    """Speech whose last 60 ms drop to a quarter of the speech level (normal natural ending)."""
    body = _tone(0.5)
    tail = _tone(0.06, amplitude=0.25 / 4)
    return np.concatenate([body, tail])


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
    assert ends_abruptly(_cut_clip(), SR) is True
    assert tail_level_vs_speech(_cut_clip(), SR) > -6.0


def test_detector_accepts_faded_and_soft_ends() -> None:
    assert ends_abruptly(_clean_clip(), SR) is False
    assert ends_abruptly(_soft_end_clip(), SR) is False


def test_detector_handles_empty_and_silent_audio() -> None:
    assert tail_level_vs_speech(np.zeros(0, dtype=np.float32), SR) is None
    assert tail_level_vs_speech(np.zeros(SR, dtype=np.float32), SR) is None
    assert ends_abruptly(np.zeros(SR, dtype=np.float32), SR) is False


def test_retry_after_cut_off_returns_clean_take() -> None:
    adapter, fake = _adapter([_cut_clip(), _clean_clip()])
    result = adapter.synthesize(SynthesisRequest(text="Hello there.", language="en", seed=42))
    assert len(fake.calls) == 2
    assert result.meta["attempts"] == 2
    assert ends_abruptly(result.samples, result.sample_rate) is False


def test_clean_first_take_is_not_retried() -> None:
    adapter, fake = _adapter([_clean_clip(), _clean_clip()])
    result = adapter.synthesize(SynthesisRequest(text="Hello there.", language="en"))
    assert len(fake.calls) == 1
    assert result.meta["attempts"] == 1


def test_retry_stops_after_max_attempts() -> None:
    adapter, fake = _adapter([_cut_clip()])
    result = adapter.synthesize(SynthesisRequest(text="Hello there.", language="en"))
    assert len(fake.calls) == 3
    assert result.meta["attempts"] == 3
    assert np.array_equal(result.samples, _cut_clip())


def test_seed_is_not_passed_to_voxcpm_generate() -> None:
    adapter, fake = _adapter([_clean_clip()])
    adapter.synthesize(SynthesisRequest(text="Hello there.", language="en", seed=7))
    assert "seed" not in fake.calls[0]
    assert fake.calls[0]["text"] == "Hello there."
