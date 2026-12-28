"""Structured error types used across engine, API and integrations."""
from __future__ import annotations

from typing import Any


class VeloraError(Exception):
    """Base error with a stable machine-readable code and HTTP status."""

    code = "velora_error"
    status_code = 500

    def __init__(self, message: str, *, hint: str | None = None, details: dict[str, Any] | None = None):
        super().__init__(message)
        self.message = message
        self.hint = hint
        self.details = details or {}

    def to_dict(self) -> dict[str, Any]:
        return {
            "error": {
                "code": self.code,
                "message": self.message,
                "hint": self.hint,
                "details": self.details,
            }
        }


class NotFoundError(VeloraError):
    code = "not_found"
    status_code = 404


class ValidationError(VeloraError):
    code = "validation_error"
    status_code = 422


class ConflictError(VeloraError):
    code = "conflict"
    status_code = 409


class AuthError(VeloraError):
    code = "auth_error"
    status_code = 401


class ForbiddenError(VeloraError):
    code = "forbidden"
    status_code = 403


class ModelNotFoundError(NotFoundError):
    code = "model_not_found"


class ModelNotInstalledError(VeloraError):
    code = "model_not_installed"
    status_code = 409


class ModelLoadError(VeloraError):
    code = "model_load_error"
    status_code = 500


class GpuOutOfMemoryError(ModelLoadError):
    code = "gpu_out_of_memory"


class CapabilityError(VeloraError):
    code = "capability_not_supported"
    status_code = 422


class EngineUnavailableError(VeloraError):
    code = "engine_unavailable"
    status_code = 503


class AudioProcessingError(VeloraError):
    code = "audio_processing_error"
    status_code = 422


class JobCancelledError(VeloraError):
    code = "job_cancelled"
    status_code = 409


class TrainingUnavailableError(VeloraError):
    code = "training_unavailable"
    status_code = 501
