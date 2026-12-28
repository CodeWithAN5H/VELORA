"""Maya 2 Native adapter — Indic language specialist (experimental on Windows).

Maya 2 Native (maya-research/maya2-native, package ``maya3``) targets Linux,
Python 3.10–3.12 and CUDA 12.8. It streams 12 languages (English + 11 Indic),
has 20 built-in voices and zero-shot cloning from 3–10 s of reference audio.
Because upstream does not support Windows or Python 3.13, VELORA reports the
environment as unavailable instead of pretending the model can load.
"""
from __future__ import annotations

import importlib.util
import inspect
import logging
import sys
from pathlib import Path

import numpy as np

from ..errors import CapabilityError, EngineUnavailableError, ModelLoadError
from .base import ModelAdapter, SynthesisRequest, SynthesisResult

log = logging.getLogger("velora.maya")


class MayaAdapter(ModelAdapter):
    def __init__(self, spec, model_dir: Path, device: str = "auto"):
        super().__init__(spec, model_dir, device=device)
        self._tts = None

    def check_environment(self) -> tuple[bool, str]:
        if sys.platform != "linux":
            return False, "Maya 2 Native upstream requires Linux (CUDA 12.8); Windows is not supported."
        if not (3, 10) <= sys.version_info[:2] <= (3, 12):
            return False, f"Maya 2 Native requires Python 3.10–3.12 (current: {sys.version_info.major}.{sys.version_info.minor})."
        if importlib.util.find_spec("maya3") is None:
            return False, "Python package 'maya3' is not installed (pip install 'maya3[server] @ git+https://github.com/MayaResearch/maya2-native')."
        return True, "ready"

    def load(self) -> None:
        ready, reason = self.check_environment()
        if not ready:
            raise EngineUnavailableError(reason)
        try:
            from maya3 import Maya3TTS  # type: ignore

            local = self.model_dir if any(self.model_dir.iterdir()) else "maya-research/maya2-native"
            self._tts = Maya3TTS.from_pretrained(str(local), max_seats=1)
            self._loaded = True
        except Exception as exc:  # noqa: BLE001
            raise ModelLoadError(f"Failed to load Maya 2 Native: {exc}") from exc

    def unload(self) -> None:
        if self._tts is not None:
            try:
                self._tts.close()
            except Exception:  # noqa: BLE001
                pass
        self._tts = None
        self._loaded = False

    def synthesize(self, request: SynthesisRequest) -> SynthesisResult:
        caps = self.spec.capabilities
        if not self._tts:
            raise ModelLoadError("Model is not loaded.")
        if request.reference_audio:
            caps.require("zero_shot_cloning")
        if request.instruction or (request.emotion and request.emotion != "neutral"):
            caps.require("style_instructions")
        lang = (request.language or "en").split("-")[0]
        if lang not in caps.supported_languages:
            raise CapabilityError(f"Language '{lang}' is not supported by {self.spec.name}.")
        kwargs: dict = {"lang": lang}
        if request.builtin_voice:
            kwargs["voice"] = request.builtin_voice
        if request.reference_audio:
            sig = inspect.signature(self._tts.generate)
            for name in ("prompt_wav_path", "reference_wav_path", "reference_audio", "ref_wav_path"):
                if name in sig.parameters:
                    kwargs[name] = str(request.reference_audio)
                    break
                kwargs.setdefault("reference_audio", str(request.reference_audio))
        try:
            wav = self._tts.generate(request.text, **kwargs)
        except Exception as exc:  # noqa: BLE001
            raise EngineUnavailableError(f"Maya generation failed: {exc}") from exc
        samples = np.asarray(wav, dtype=np.float32)
        return SynthesisResult(samples=samples, sample_rate=24000, meta={"engine": "maya2-native"})
