"""System routes: health, status, settings, storage, backups, expression presets."""
from __future__ import annotations

import time
from typing import Any

from fastapi import APIRouter, Depends

from velora_core import APP_NAME, APP_VERSION
from velora_core.audio.ffmpeg import ffmpeg_available
from velora_core.expression import available_controls, list_emotions
from velora_core.storage.db import utcnow

from ..deps import get_services
from ..schemas import SettingsUpdateRequest, StorageUpdateRequest

router = APIRouter(prefix="/v1", tags=["system"])


@router.get("/health", summary="Health check")
def health(app=Depends(get_services)) -> dict[str, Any]:
    return {
        "status": "ok",
        "product": APP_NAME,
        "version": APP_VERSION,
        "time": utcnow(),
        "started_at": app.started_at,
        "auth_required": auth_required(app),
    }


def auth_required(app) -> bool:
    mode = app.settings.auth_mode
    if mode == "off":
        return False
    if mode == "required":
        return True
    return app.keys.has_active_keys()


@router.get("/status", summary="Application status snapshot")
def status(app=Depends(get_services)) -> dict[str, Any]:
    models = app.models.status()
    return {
        "product": APP_NAME,
        "version": APP_VERSION,
        "time": utcnow(),
        "uptime_seconds": _uptime(app.started_at),
        "models": models,
        "jobs": {
            "active": app.jobs.active_count(),
            "max_queue_size": app.jobs.max_queue,
            "recent": app.jobs.list(limit=10),
        },
        "ffmpeg_available": ffmpeg_available(),
        "storage": app.storage.to_dict(),
        "home": str(app.home),
        "auth_required": auth_required(app),
        "voice_count": len(app.voices.list()),
        "settings": {"host": app.settings.host, "port": app.settings.port, "auth_mode": app.settings.auth_mode},
    }


def _uptime(started: str) -> float:
    from datetime import datetime, timezone

    try:
        delta = datetime.now(timezone.utc) - datetime.fromisoformat(started)
        return round(delta.total_seconds(), 1)
    except ValueError:
        return 0.0


@router.get("/gpu", summary="GPU and CUDA information")
def gpu(app=Depends(get_services)) -> dict[str, Any]:
    model_status = app.models.status()
    return model_status["gpu"] | {"cuda": model_status["cuda"], "ffmpeg_available": ffmpeg_available()}


@router.get("/settings", summary="Get all settings")
def get_settings(app=Depends(get_services)) -> dict[str, Any]:
    return {
        "prefs": app.prefs(),
        "storage": app.storage.to_dict(),
        "storage_overrides": app.storage.overrides(),
        "launch": {"host": app.settings.host, "port": app.settings.port, "auth_mode": app.settings.auth_mode, "home": str(app.home)},
        "version": APP_VERSION,
    }


@router.put("/settings", summary="Update preferences and storage locations")
def update_settings(body: SettingsUpdateRequest, app=Depends(get_services)) -> dict[str, Any]:
    if body.prefs:
        app.update_prefs(body.prefs)
    if body.storage is not None:
        app.update_storage({k: (v or "") for k, v in body.storage.items()})
    return get_settings(app)


@router.get("/storage", summary="Storage locations")
def get_storage(app=Depends(get_services)) -> dict[str, Any]:
    return {"locations": app.storage.to_dict(), "overrides": app.storage.overrides(), "home": str(app.home)}


@router.put("/storage", summary="Change storage locations")
def update_storage(body: StorageUpdateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return {"locations": app.update_storage({k: (v or "") for k, v in body.storage.items()}), "overrides": app.storage.overrides()}


@router.post("/backups", summary="Create a backup")
def create_backup(label: str = "manual", include_generated: bool = False, app=Depends(get_services)) -> dict[str, Any]:
    return app.backups.create(label=label, include_generated=include_generated)


@router.get("/backups", summary="List backups")
def list_backups(app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.backups.list()


@router.post("/backups/{filename}/restore", summary="Restore a backup")
def restore_backup(filename: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.backups.restore(filename)


@router.get("/emotions", summary="Emotion presets")
def emotions() -> list[dict[str, Any]]:
    return list_emotions()


@router.get("/expression/controls", summary="Expression controls supported by a model")
def expression_controls(model_id: str | None = None, app=Depends(get_services)) -> dict[str, Any]:
    if model_id:
        model = app.models.get_model(model_id)
        caps = model["capabilities"]
    else:
        loaded = app.models.status()["loaded_model"]
        model = app.models.get_model(loaded["id"]) if loaded else app.models.get_model("voxcpm2")
        caps = model["capabilities"]
    return {
        "model_id": model["id"],
        "model_name": model["name"],
        "controls": available_controls_from_dict(caps),
        "emotions": list_emotions(),
    }


def available_controls_from_dict(caps: dict[str, Any]) -> dict[str, bool]:
    class _C:
        emotion_control = caps.get("supports_emotion_control", False)
        style_instructions = caps.get("supports_style_instructions", False)
        pace_control = caps.get("supports_pace_control", False)
        pause_cues = caps.get("supports_pause_cues", False)
        emphasis = caps.get("supports_emphasis", False)
        voice_design = caps.get("supports_voice_design", False)
        zero_shot_cloning = caps.get("supports_zero_shot_cloning", False)

    return available_controls(_C)  # type: ignore[arg-type]
