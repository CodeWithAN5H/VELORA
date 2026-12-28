"""Developer Hub routes: API keys, request logs, integration info."""
from __future__ import annotations

import sys
from typing import Any

from fastapi import APIRouter, Depends, status

from velora_core import APP_VERSION
from velora_core.storage.db import utcnow

from ..deps import get_services
from ..schemas import KeyCreateRequest

router = APIRouter(prefix="/v1", tags=["developer"])


@router.get("/keys", summary="List API key metadata (never the secret)")
def list_keys(app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.keys.list()


@router.post("/keys", status_code=status.HTTP_201_CREATED, summary="Create an API key (secret shown once)")
def create_key(body: KeyCreateRequest, app=Depends(get_services)) -> dict[str, Any]:
    created = app.keys.create(body.name)
    created["notice"] = "Store this key now. VELORA keeps only a salted hash and cannot show it again."
    return created


@router.post("/keys/{key_id}/revoke", summary="Revoke an API key")
def revoke_key(key_id: str, app=Depends(get_services)) -> dict[str, Any]:
    ok = app.keys.revoke(key_id)
    return {"revoked": ok, "id": key_id}


@router.delete("/keys/{key_id}", summary="Delete an API key record")
def delete_key(key_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return {"deleted": app.keys.delete(key_id), "id": key_id}


@router.get("/logs", summary="Recent API request logs")
def request_logs(limit: int = 100, app=Depends(get_services)) -> list[dict[str, Any]]:
    rows = app.db.query("SELECT * FROM request_logs ORDER BY id DESC LIMIT ?", (max(1, min(500, limit)),))
    return [
        {
            "id": r.get("id"),
            "created_at": r.get("ts"),
            "method": r.get("method"),
            "path": r.get("path"),
            "status_code": r.get("status"),
            "duration_ms": r.get("latency_ms"),
            "client": r.get("client"),
        }
        for r in rows
    ]


@router.delete("/logs", summary="Clear API request logs")
def clear_logs(app=Depends(get_services)) -> dict[str, Any]:
    app.db.execute("DELETE FROM request_logs")
    return {"cleared": True}


@router.get("/developer", summary="Integration overview: SDK, CLI, MCP and server info")
def developer_info(app=Depends(get_services)) -> dict[str, Any]:
    base = f"http://{app.settings.host}:{app.settings.port}"
    from ..routes.system import auth_required

    return {
        "version": APP_VERSION,
        "python": sys.version.split()[0],
        "server": {
            "running": True,
            "base_url": base,
            "api_url": f"{base}/v1",
            "docs_url": f"{base}/docs",
            "openapi_url": f"{base}/openapi.json",
            "websocket_url": f"{base}/v1/ws",
            "auth_required": auth_required(app),
            "auth_mode": app.settings.auth_mode,
            "host": app.settings.host,
            "port": app.settings.port,
        },
        "stats": {
            "requests_logged": app.db.query_one("SELECT COUNT(*) AS c FROM request_logs")["c"],
            "active_keys": len([k for k in app.keys.list() if k["active"]]),
            "active_jobs": app.jobs.active_count(),
            "jobs_completed": app.db.query_one("SELECT COUNT(*) AS c FROM generation_jobs WHERE status='completed'")["c"],
        },
        "sdk": {
            "install": "pip install -e sdk/python   # inside the VELORA repository",
            "snippet": (
                "from velora import VeloraClient\n\n"
                f"client = VeloraClient(\"{base}\", api_key=\"vlr_...\")\n"
                "voices = client.voices.list()\n"
                "job = client.speech.generate(text=\"Welcome to VELORA.\", voice_id=\"voice_...\", language=\"en\")\n"
                "audio = client.jobs.wait(job[\"id\"])\n"
                "client.assets.download(audio[\"result\"][\"id\"], \"output.wav\")"
            ),
        },
        "cli": {
            "install": "pip install -e .",
            "snippet": (
                "velora status\nvelora models list\nvelora voices list\n"
                "velora generate --text \"Hello world\" --voice <voice_id> --output output.wav\nvelora jobs list"
            ),
        },
        "mcp": {
            "command": "velora-mcp",
            "config": {
                "mcpServers": {
                    "velora": {
                        "command": "velora-mcp",
                        "env": {"VELORA_API_URL": base, "VELORA_API_KEY": "vlr_..."},
                    }
                }
            },
            "tools": [
                "list_models", "get_model_status", "load_model", "unload_model", "list_voices", "get_voice",
                "generate_speech", "get_generation_job", "cancel_generation_job", "list_projects",
                "create_dubbing_job", "get_dubbing_job",
            ],
        },
        "generated_at": utcnow(),
    }
