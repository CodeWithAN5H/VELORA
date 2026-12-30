"""Audio Workshop routes."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, File, UploadFile, status

from velora_core.storage.paths import ALLOWED_AUDIO_EXT, validate_extension

from ..deps import get_services
from ..schemas import WorkshopBatchRequest, WorkshopProcessRequest, WorkshopStitchRequest

router = APIRouter(prefix="/v1/workshop", tags=["workshop"])


@router.get("", summary="List workshop clips")
def list_clips(app=Depends(get_services)) -> list[dict[str, Any]]:
    rows = app.db.query("SELECT * FROM audio_assets WHERE source = 'workshop' ORDER BY created_at DESC LIMIT 100")
    return [app.generation._normalize_asset(r) for r in rows]


@router.post("/import", status_code=status.HTTP_201_CREATED, summary="Import an audio clip")
async def import_clip(file: UploadFile = File(...), app=Depends(get_services)) -> dict[str, Any]:
    validate_extension(file.filename or "audio.wav", ALLOWED_AUDIO_EXT)
    return app.workshop.import_audio(file.filename or "audio.wav", await file.read())


@router.get("/{asset_id}", summary="Clip details, metrics, silence gaps and waveform")
def clip_details(asset_id: str, silence_threshold_db: float = -44.0, app=Depends(get_services)) -> dict[str, Any]:
    return app.workshop.details(asset_id, silence_threshold_db=silence_threshold_db)


@router.post("/{asset_id}/process", status_code=status.HTTP_201_CREATED, summary="Trim, clean, normalize and convert")
def process_clip(asset_id: str, body: WorkshopProcessRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.workshop.process(asset_id, **body.model_dump())


@router.post("/stitch", status_code=status.HTTP_201_CREATED, summary="Stitch clips into one file")
def stitch_clips(body: WorkshopStitchRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.workshop.stitch(body.asset_ids, gap_ms=body.gap_ms, output_format=body.output_format, filename=body.filename)


@router.post("/batch", summary="Batch process clips")
def batch_process(body: WorkshopBatchRequest, app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.workshop.batch_process(body.asset_ids, body.options.model_dump())
