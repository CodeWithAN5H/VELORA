"""VoxCPM2 adapter (primary multilingual engine).

Uses the official ``voxcpm`` Python package and local weights downloaded through
the model manager. VoxCPM2 supports 30 languages, zero-shot cloning
(``reference_wav_path``), voice design / style instructions (bracketed control
instruction prepended to the text) and 48 kHz output. It needs about 8 GB VRAM
in BF16; the RTX 3060 12 GB fits one loaded instance at a time.
"""
from __future__ import annotations

import importlib.util
import logging
import math
import random
from pathlib import Path

import numpy as np

from ..errors import CapabilityError, EngineUnavailableError, GpuOutOfMemoryError, ModelLoadError
from .base import ModelAdapter, SynthesisRequest, SynthesisResult

log = logging.getLogger("velora.voxcpm")

# VoxCPM2 can stop on its own stop token before the last word is finished
# (upstream issue OpenBMB/VoxCPM #213). Such a clip ends at full speech level
# with no decay. Retry the generation when the end looks cut off.
_MAX_ATTEMPTS = 3
_ABRUPT_TAIL_DB = -6.0


def tail_level_vs_speech(samples: np.ndarray, sample_rate: int) -> float | None:
    """Level of the last 40 ms of speech minus the level of all speech, in dB.

    The end of the clip is the last sample above -50 dBFS, so trailing silence
    does not hide an abrupt end. Returns None if the clip has no speech.
    """
    mono = np.asarray(samples, dtype=np.float32)
    if mono.ndim > 1:
        mono = mono.mean(axis=1)
    mono = mono.reshape(-1)
    if mono.size == 0 or sample_rate <= 0:
        return None
    threshold = 10 ** (-50 / 20)
    active = np.flatnonzero(np.abs(mono) > threshold)
    if active.size == 0:
        return None
    speech = float(np.sqrt(np.mean(np.square(mono[active], dtype=np.float64))))
    if speech <= 0:
        return None
    last = int(active[-1])
    window = max(1, int(0.04 * sample_rate))
    tail = float(np.sqrt(np.mean(np.square(mono[max(0, last - window + 1): last + 1], dtype=np.float64))))
    return 20 * math.log10((tail + 1e-9) / (speech + 1e-9))


def ends_abruptly(samples: np.ndarray, sample_rate: int, threshold_db: float = _ABRUPT_TAIL_DB) -> bool:
    """True when the clip stops at full speech level with no fade-out."""
    level = tail_level_vs_speech(samples, sample_rate)
    return level is not None and level > threshold_db


class VoxCPMAdapter(ModelAdapter):
    def __init__(self, spec, model_dir: Path, device: str = "auto"):
        super().__init__(spec, model_dir, device=device)
        self._model = None

    def check_environment(self) -> tuple[bool, str]:
        if importlib.util.find_spec("voxcpm") is None:
            return False, "Python package 'voxcpm' is not installed. Run: pip install voxcpm torch"
        if importlib.util.find_spec("torch") is None:
            return False, "PyTorch is not installed. Install it with CUDA support for this GPU."
        return True, "ready"

    def _resolve_device(self) -> str:
        import torch  # type: ignore

        if self.device == "auto":
            return "cuda" if torch.cuda.is_available() else "cpu"
        return self.device

    def load(self) -> None:
        ready, reason = self.check_environment()
        if not ready:
            raise EngineUnavailableError(reason)
        try:
            import torch  # type: ignore
            from voxcpm import VoxCPM  # type: ignore

            device = self._resolve_device()
            if device == "cuda" and not torch.cuda.is_available():
                raise EngineUnavailableError(
                    "CUDA is not available. VoxCPM2 can run on CPU, but it is slow.",
                    hint="Set device='cpu' explicitly to allow CPU fallback.",
                )
            if not any(self.model_dir.glob("*.safetensors")) and not any(self.model_dir.glob("*.bin")):
                raise ModelLoadError(
                    "VoxCPM2 weights were not found on disk.",
                    hint="Download the model from the Models section first.",
                )
            self._patch_safetensors_loader()
            self._model = VoxCPM.from_pretrained(
                str(self.model_dir), load_denoiser=False, device=device, local_files_only=True, optimize=False
            )
            self.device = device
            self._loaded = True
            log.info("VoxCPM2 loaded on %s", device)
        except (EngineUnavailableError, ModelLoadError):
            raise
        except Exception as exc:  # noqa: BLE001
            if _is_oom(exc):
                raise GpuOutOfMemoryError(
                    f"Not enough GPU memory to load VoxCPM2: {exc}",
                    hint="Close other GPU apps, or unload the current model and try again.",
                ) from exc
            raise ModelLoadError(f"Failed to load VoxCPM2: {exc}") from exc

    @staticmethod
    def _patch_safetensors_loader() -> None:
        """Load the 4.3 GB VoxCPM2 checkpoint with ``pread`` instead of ``mmap``.

        On Windows with torch 2.9 + safetensors 0.8, the default mmap path crashes with
        an access violation inside ``load_file`` when a CUDA model already exists in the
        same process. The ``pread`` backend reads the same file without the crash.
        """
        import sys

        try:
            import safetensors.torch as st
        except Exception:  # noqa: BLE001
            return
        current = getattr(st, "load_file", None)
        if current is None or getattr(current, "_velora_pread", False):
            return
        original = current

        def load_file_pread(filename, device="cpu", *, backend="pread"):
            return original(filename, device, backend=backend)

        load_file_pread._velora_pread = True  # type: ignore[attr-defined]
        st.load_file = load_file_pread
        for name in ("voxcpm.model.voxcpm2", "voxcpm.model.voxcpm"):
            module = sys.modules.get(name)
            if module is not None and hasattr(module, "load_file"):
                module.load_file = load_file_pread

    def unload(self) -> None:
        self._model = None
        self._loaded = False
        try:
            import gc

            gc.collect()
            torch = importlib.import_module("torch")
            if torch.cuda.is_available():
                torch.cuda.empty_cache()
        except Exception:  # noqa: BLE001
            pass

    def synthesize(self, request: SynthesisRequest) -> SynthesisResult:
        caps = self.spec.capabilities
        if not self._model:
            raise ModelLoadError("Model is not loaded.")
        if request.language and request.language.split("-")[0] not in caps.supported_languages:
            raise CapabilityError(
                f"Language '{request.language}' is not supported by {self.spec.name}.",
                details={"supported": caps.supported_languages},
            )
        if request.reference_audio:
            caps.require("zero_shot_cloning")

        text = request.text
        control_parts: list[str] = []
        if request.emotion and request.emotion != "neutral" and caps.emotion_control:
            control_parts.append(request.emotion)
        if request.instruction and caps.style_instructions:
            control_parts.append(request.instruction.strip())
        if control_parts:
            # VoxCPM2 voice-design / controllable cloning: parenthesized control instruction
            # is prepended to the text to synthesize.
            text = f"({', '.join(control_parts)}){text}"

        kwargs = {
            "text": text,
            "cfg_value": float(request.cfg_value),
            "inference_timesteps": int(request.inference_timesteps),
        }
        if request.reference_audio:
            kwargs["reference_wav_path"] = str(request.reference_audio)
        sample_rate = int(getattr(self._model, "tts_model", self._model).sample_rate)
        # voxcpm.generate has no seed argument: seed torch directly, and give each
        # retry a different seed so a cut-off result is not repeated.
        base_seed = int(request.seed) if request.seed is not None else random.randrange(2**31 - 1)
        attempts = 0
        for attempt in range(_MAX_ATTEMPTS):
            attempts = attempt + 1
            _seed_torch(base_seed + attempt)
            try:
                wav = self._model.generate(**kwargs)
            except Exception as exc:  # noqa: BLE001
                if _is_oom(exc):
                    raise GpuOutOfMemoryError(
                        "GPU ran out of memory during generation.",
                        hint="Use a shorter text block, unload other models, or retry.",
                    ) from exc
                raise EngineUnavailableError(f"VoxCPM2 generation failed: {exc}") from exc
            samples = np.asarray(wav, dtype=np.float32)
            if not ends_abruptly(samples, sample_rate):
                break
            if attempt + 1 < _MAX_ATTEMPTS:
                log.warning("VoxCPM2 output ended abruptly (attempt %d/%d), retrying", attempts, _MAX_ATTEMPTS)
            else:
                log.warning("VoxCPM2 output still ended abruptly after %d attempts", attempts)
        return SynthesisResult(samples=samples, sample_rate=sample_rate, meta={"engine": "voxcpm2", "attempts": attempts})


def _seed_torch(seed: int) -> None:
    try:
        import torch  # type: ignore
    except Exception:  # noqa: BLE001
        return
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)


def _is_oom(exc: BaseException) -> bool:
    name = type(exc).__name__.lower()
    text = str(exc).lower()
    return "outofmemory" in name or "out of memory" in text or "cuda error: out of memory" in text
