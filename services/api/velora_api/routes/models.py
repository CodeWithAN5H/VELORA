"""Model management routes."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, status

from ..deps import get_services
from ..schemas import ModelLoadRequest

router = APIRouter(prefix="/v1/models", tags=["models"])


@router.get("", summary="List models and their status")
def list_models(app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.models.list_models()


@router.get("/status", summary="Model manager status (loaded model, GPU, CUDA)")
def model_status(app=Depends(get_services)) -> dict[str, Any]:
    return app.models.status()


@router.post("/load", summary="Load a model (unloads the current one first)")
def load_model(body: ModelLoadRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.models.load(body.model_id, device=body.device)


@router.post("/unload", summary="Unload the loaded model")
def unload_model(app=Depends(get_services)) -> dict[str, Any]:
    return app.models.unload()


@router.post("/download/{model_id}", status_code=status.HTTP_202_ACCEPTED, summary="Start a model download")
def download_model(model_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.models.start_download(model_id)


@router.post("/download/{model_id}/cancel", summary="Cancel a model download")
def cancel_download(model_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return {"cancelled": app.models.cancel_download(model_id)}


@router.get("/{model_id}", summary="Get one model")
def get_model(model_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.models.get_model(model_id)


@router.get("/{model_id}/training-requirements", summary="Fine-tuning requirements for a model")
def training_requirements(model_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.training.requirements(model_id)


@router.delete("/{model_id}", summary="Delete installed model weights")
def delete_model(model_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.models.delete_model(model_id)
    return {"deleted": model_id}
