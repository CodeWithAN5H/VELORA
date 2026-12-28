"""Advanced voice fine-tuning routes."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, File, UploadFile, status

from velora_core.errors import ValidationError
from velora_core.storage.paths import ALLOWED_AUDIO_EXT, validate_extension

from ..deps import get_services
from ..schemas import TrainingStartRequest

router = APIRouter(prefix="/v1/training", tags=["training"])


@router.get("/requirements", summary="Fine-tuning requirements and machine capability check")
def requirements(model_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.training.requirements(model_id)


@router.get("/datasets", summary="List validated training datasets")
def list_datasets(app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.training.list_datasets()


@router.post("/datasets", status_code=status.HTTP_201_CREATED, summary="Validate and prepare a training dataset")
async def create_dataset(files: list[UploadFile] = File(...), app=Depends(get_services)) -> dict[str, Any]:
    if not files:
        raise ValidationError("Upload at least one audio file.")
    payload: list[tuple[str, bytes]] = []
    for file in files:
        validate_extension(file.filename or "clip.wav", ALLOWED_AUDIO_EXT)
        payload.append((file.filename or "clip.wav", await file.read()))
    return app.training.validate_dataset(payload)


@router.get("/datasets/{dataset_id}", summary="Get a training dataset report")
def get_dataset(dataset_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.training.get_dataset(dataset_id)


@router.post("/start", summary="Start fine-tuning (gated by model support and GPU memory)")
def start_training(body: TrainingStartRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.training.start_training(
        model_id=body.model_id,
        dataset_id=body.dataset_id,
        voice_name=body.voice_name,
        method=body.method,
        epochs=body.epochs,
        lora_rank=body.lora_rank,
    )
