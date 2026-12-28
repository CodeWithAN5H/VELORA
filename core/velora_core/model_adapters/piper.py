"""Piper ONNX adapter — small, fast, CPU-friendly baseline TTS engine.

Piper is a real neural TTS model that runs offline on CPU through onnxruntime.
It does not support voice cloning or emotion instructions; its capabilities
declare that honestly so the UI hides unsupported controls.
"""
from __future__ import annotations

import importlib.util
import logging
from pathlib import Path

import numpy as np

from ..errors import CapabilityError, EngineUnavailableError, ModelLoadError
from .base import ModelAdapter, SynthesisRequest, SynthesisResult

log = logging.getLogger("velora.piper")


class PiperAdapter(ModelAdapter):
    def __init__(self, spec, model_dir: Path, device: str = "cpu"):
        super().__init__(spec, model_dir, device="cpu")
        self._voice = None

    def check_environment(self) -> tuple[bool, str]:
        if importlib.util.find_spec("piper_tts") is None and importlib.util.find_spec("piper") is None:
            return False, "Python package 'piper-tts' is not installed. Run: pip install piper-tts"
        return True, "ready"

    def _find_model(self) -> Path:
        candidates = sorted(self.model_dir.glob("*.onnx"))
        if not candidates:
            raise ModelLoadError(
                f"No Piper .onnx weights found in {self.model_dir}",
                hint="Download the model from the Models section first.",
            )
        return candidates[0]

    def load(self) -> None:
        ready, reason = self.check_environment()
        if not ready:
            raise EngineUnavailableError(reason)
        try:
            from piper import PiperVoice  # type: ignore

            onnx_path = self._find_model()
            self._voice = PiperVoice.load(str(onnx_path))
            self._loaded = True
            log.info("Piper voice loaded: %s", onnx_path.name)
        except Exception as exc:  # noqa: BLE001
            raise ModelLoadError(f"Failed to load Piper model: {exc}") from exc

    def unload(self) -> None:
        self._voice = None
        self._loaded = False

    def synthesize(self, request: SynthesisRequest) -> SynthesisResult:
        caps = self.spec.capabilities
        if not caps.text_to_speech:
            raise CapabilityError("This model does not support text to speech.")
        if request.reference_audio:
            caps.require("zero_shot_cloning")
        if request.instruction:
            caps.require("style_instructions")
        if not self._voice:
            raise ModelLoadError("Model is not loaded.")
        from piper import SynthesisConfig  # type: ignore

        length_scale = max(0.5, min(2.0, 1.0 / max(0.3, min(2.0, request.pace))))
        syn = SynthesisConfig(length_scale=length_scale)
        chunks = []
        sample_rate = getattr(self._voice.config, "sample_rate", 22050)
        for chunk in self._voice.synthesize(request.text, syn):
            chunks.append(np.asarray(chunk.audio_float_array, dtype=np.float32))
            sample_rate = chunk.sample_rate
        if not chunks:
            raise EngineUnavailableError("Piper returned no audio for this text.")
        samples = np.concatenate(chunks)
        return SynthesisResult(samples=samples, sample_rate=int(sample_rate), meta={"engine": "piper"})
