"""Model adapter interface and capability declarations."""
from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import asdict, dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any

import numpy as np

from ..errors import CapabilityError


class ModelStatus(str, Enum):
    NOT_INSTALLED = "not_installed"
    DOWNLOADING = "downloading"
    INSTALLED = "installed"
    LOADING = "loading"
    LOADED = "loaded"
    ERROR = "error"
    UNAVAILABLE = "unavailable"


@dataclass
class ModelCapabilities:
    """Only declare what the adapter actually implements for the specific model."""

    text_to_speech: bool = False
    zero_shot_cloning: bool = False
    voice_design: bool = False
    emotion_control: bool = False
    style_instructions: bool = False
    pause_cues: bool = True
    emphasis: bool = False
    pace_control: bool = True
    streaming: bool = False
    fine_tuning: bool = False
    output_sample_rates: list[int] = field(default_factory=lambda: [22050])
    supported_languages: list[str] = field(default_factory=lambda: ["en"])
    builtin_voices: list[str] = field(default_factory=list)

    def supports(self, capability: str) -> bool:
        return bool(getattr(self, capability, False))

    def require(self, capability: str) -> None:
        if not self.supports(capability):
            raise CapabilityError(
                f"Capability '{capability}' is not supported by this model.",
                hint="Choose a model that declares this capability, or remove the related control.",
            )

    def to_dict(self) -> dict[str, Any]:
        data = asdict(self)
        flags = {
            "text_to_speech",
            "zero_shot_cloning",
            "voice_design",
            "emotion_control",
            "style_instructions",
            "pause_cues",
            "emphasis",
            "pace_control",
            "streaming",
            "fine_tuning",
        }
        return {("supports_" + k if k in flags else k): v for k, v in data.items()}


@dataclass
class ModelSpec:
    id: str
    name: str
    engine: str
    family: str
    description: str
    license: str
    source_url: str
    hf_repo: str | None
    hf_files: list[str]
    capabilities: ModelCapabilities
    size_bytes: int = 0
    vram_gb: float = 0.0
    python_requirement: str = ""
    platform_notes: str = ""
    default: bool = False

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "name": self.name,
            "engine": self.engine,
            "family": self.family,
            "description": self.description,
            "license": self.license,
            "source_url": self.source_url,
            "size_bytes": self.size_bytes,
            "vram_gb": self.vram_gb,
            "python_requirement": self.python_requirement,
            "platform_notes": self.platform_notes,
            "default": self.default,
            "capabilities": self.capabilities.to_dict(),
        }


@dataclass
class SynthesisRequest:
    text: str
    language: str = "en"
    reference_audio: str | None = None
    reference_text: str | None = None
    prompt_audio: str | None = None
    prompt_text: str | None = None
    builtin_voice: str | None = None
    emotion: str = "neutral"
    instruction: str | None = None
    pace: float = 1.0
    pause_ms: int = 350
    emphasis: bool = False
    seed: int | None = None
    cfg_value: float = 2.0
    inference_timesteps: int = 10


@dataclass
class SynthesisResult:
    samples: np.ndarray
    sample_rate: int
    meta: dict[str, Any] = field(default_factory=dict)


class ModelAdapter(ABC):
    """A model-specific engine implementation. One adapter instance is bound to one model dir."""

    spec: ModelSpec

    def __init__(self, spec: ModelSpec, model_dir: Path, device: str = "auto"):
        self.spec = spec
        self.model_dir = Path(model_dir)
        self.device = device
        self._loaded = False

    @abstractmethod
    def check_environment(self) -> tuple[bool, str]:
        """Return (ready, reason). Checks Python deps and platform only, not weights."""

    @abstractmethod
    def load(self) -> None:
        """Load model weights into memory/GPU."""

    @abstractmethod
    def unload(self) -> None:
        """Release model weights and GPU memory."""

    @abstractmethod
    def synthesize(self, request: SynthesisRequest) -> SynthesisResult:
        """Generate speech samples as float32 at the returned sample rate."""

    @property
    def loaded(self) -> bool:
        return self._loaded

    def describe(self) -> dict[str, Any]:
        ready, reason = self.check_environment()
        return {
            "model_id": self.spec.id,
            "engine": self.spec.engine,
            "loaded": self.loaded,
            "environment_ready": ready,
            "environment_reason": reason,
            "device": self.device,
        }
