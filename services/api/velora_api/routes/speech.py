"""Speech generation, jobs, audio assets and export routes."""
from __future__ import annotations

import tempfile
from pathlib import Path
from typing import Any

from fastapi import APIRouter, Depends, status
from fastapi.responses import FileResponse, Response

from velora_core.errors import NotFoundError, ValidationError
from velora_core.generation.service import SpeechRequest

from ..deps import get_services
from ..schemas import ExportRequest, JobCreateRequest, SpeechRequestSchema

router = APIRouter(prefix="/v1", tags=["speech"])


def _to_service_request(body: SpeechRequestSchema, app) -> SpeechRequest:
    voice_id = body.voice_id
    builtin_voice = body.builtin_voice
    if body.voice and not voice_id and not builtin_voice:
        # OpenAI-compatible "voice": a known voice profile id wins, otherwise it is a built-in voice name.
        if app.db.query_one("SELECT id FROM voices WHERE id = ?", (body.voice,)):
            voice_id = body.voice
        else:
            builtin_voice = body.voice
    return SpeechRequest(
        text=body.resolved_text(),
        model_id=body.resolved_model(),
        voice_id=voice_id,
        builtin_voice=builtin_voice,
        language=body.language,
        emotion=body.emotion,
        intensity=body.intensity,
        style=body.style,
        instruction=body.instruction,
        pace=body.pace,
        pause_ms=body.pause_ms,
        emphasis=body.emphasis,
        seed=body.seed,
        cfg_value=body.cfg_value,
        inference_timesteps=body.inference_timesteps,
        auto_master=body.auto_master,
        trim_silence=body.trim_silence,
        device=body.device,
        source="generate",
    )


@router.post("/audio/speech", summary="Generate speech (OpenAI-compatible synchronous endpoint)")
def speech(body: SpeechRequestSchema, app=Depends(get_services)) -> Any:
    req = _to_service_request(body, app)
    if body.async_mode:
        job = app.generation.submit(req)
        return _job_accepted(job)
    result = app.generation.synthesize(req)
    fmt = (body.response_format or "wav").lower().lstrip(".")
    if fmt not in {"wav", "mp3", "flac", "ogg"}:
        raise ValidationError(f"Unsupported response_format: {fmt}")
    asset = app.generation.get_asset(result["id"])
    path = app.generation.asset_path(asset)
    headers = {
        "X-Velora-Asset-Id": asset["id"],
        "X-Velora-Duration": str(asset["duration"]),
        "X-Velora-Model": str(asset["meta"].get("model_id", "")),
        "X-Velora-RTF": str(result.get("rtf", "")),
    }
    if fmt == asset["path"].rsplit(".", 1)[-1]:
        return Response(content=path.read_bytes(), media_type=asset["media_type"], headers=headers)
    exported = app.generation.export(asset["id"], fmt=fmt)
    exp_path = app.generation.asset_path(app.generation.get_asset(exported["id"]))
    content = exp_path.read_bytes()
    app.generation.delete_asset(exported["id"])
    return Response(content=content, media_type=exported["media_type"], headers=headers)


def _job_accepted(job: dict[str, Any]) -> Any:
    from fastapi.responses import JSONResponse

    return JSONResponse(status_code=202, content=job)


@router.post("/jobs", status_code=status.HTTP_202_ACCEPTED, summary="Create a generation job")
def create_job(body: JobCreateRequest, app=Depends(get_services)) -> Any:
    req = _to_service_request(body.params, app)
    job = app.generation.submit(req)
    return _job_accepted(job)


@router.get("/jobs", summary="List jobs")
def list_jobs(kind: str | None = None, state: str | None = None, limit: int = 50, app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.jobs.list(kind=kind, status=state, limit=max(1, min(200, limit)))


@router.get("/jobs/{job_id}", summary="Get a job")
def get_job(job_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.jobs.get(job_id)


@router.post("/jobs/{job_id}/cancel", summary="Cancel a job")
def cancel_job(job_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.jobs.cancel(job_id)


@router.get("/jobs/{job_id}/audio", summary="Download the audio produced by a job")
def job_audio(job_id: str, app=Depends(get_services)) -> FileResponse:
    job = app.jobs.get(job_id)
    result = job.get("result") or {}
    asset_id = result.get("id") or (result.get("asset") or {}).get("id")
    if not asset_id:
        raise NotFoundError("Job has no audio yet.")
    asset = app.generation.get_asset(asset_id)
    path = app.generation.asset_path(asset)
    if not path.exists():
        raise NotFoundError("Audio file is missing from storage.")
    return FileResponse(path, media_type=asset["media_type"], filename=asset["filename"])


@router.get("/assets/{asset_id}", summary="Download an audio asset")
def get_asset_file(asset_id: str, app=Depends(get_services)) -> FileResponse:
    asset = app.generation.get_asset(asset_id)
    path = app.generation.asset_path(asset)
    if not path.exists():
        raise NotFoundError("Audio file is missing from storage.")
    return FileResponse(path, media_type=asset["media_type"], filename=asset["meta"].get("filename") or asset["filename"])


@router.get("/assets/{asset_id}/info", summary="Audio asset metadata")
def get_asset_info(asset_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.generation.get_asset(asset_id)


@router.get("/assets/{asset_id}/waveform", summary="Waveform peaks for an asset")
def get_asset_waveform(asset_id: str, buckets: int = 140, app=Depends(get_services)) -> dict[str, Any]:
    return {"peaks": app.generation.waveform(asset_id, buckets=max(16, min(800, buckets)))}


@router.delete("/assets/{asset_id}", summary="Delete an audio asset")
def delete_asset(asset_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.generation.delete_asset(asset_id)
    return {"deleted": asset_id}


@router.post("/assets/{asset_id}/export", status_code=status.HTTP_201_CREATED, summary="Export audio in another format")
def export_asset(asset_id: str, body: ExportRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.generation.export(
        asset_id,
        fmt=body.format,
        sample_rate=body.sample_rate,
        channels=body.channels,
        bitrate=body.bitrate,
        normalize_lufs=body.normalize_lufs,
        filename=body.filename,
    )


@router.get("/history", summary="Generation history")
def history(limit: int = 30, app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.generation.history(limit=max(1, min(200, limit)))
