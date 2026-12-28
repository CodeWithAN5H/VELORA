"""Pluggable model adapters."""
from .base import (  # noqa: F401
    ModelAdapter,
    ModelCapabilities,
    ModelSpec,
    ModelStatus,
    SynthesisRequest,
    SynthesisResult,
)
from .catalog import CATALOG_BY_ID, MODEL_CATALOG  # noqa: F401
from .maya import MayaAdapter  # noqa: F401
from .piper import PiperAdapter  # noqa: F401
from .voxcpm import VoxCPMAdapter  # noqa: F401

ADAPTERS: dict[str, type[ModelAdapter]] = {
    "piper": PiperAdapter,
    "voxcpm": VoxCPMAdapter,
    "maya": MayaAdapter,
}


def create_adapter(spec: ModelSpec, model_dir, device: str = "auto") -> ModelAdapter:
    cls = ADAPTERS.get(spec.engine)
    if cls is None:
        raise KeyError(f"No adapter registered for engine '{spec.engine}'")
    return cls(spec, model_dir, device=device)
