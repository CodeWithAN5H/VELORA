"""WebSocket route for real-time job and model status."""
from __future__ import annotations

import asyncio
from typing import Any

from fastapi import APIRouter, WebSocket, WebSocketDisconnect

router = APIRouter(tags=["websocket"])


@router.websocket("/v1/ws")
async def websocket_endpoint(websocket: WebSocket) -> None:
    app = websocket.app.state.velora
    hub = app.hub
    # Optional auth: ?api_key=... when keys are active.
    from .system import auth_required

    if auth_required(app):
        token = websocket.query_params.get("api_key") or websocket.headers.get("x-api-key")
        if not token or not await asyncio.to_thread(app.keys.verify, token):
            await websocket.close(code=4401)
            return
    await websocket.accept()
    queue = hub.subscribe(asyncio.get_running_loop())
    try:
        await websocket.send_json({"event": "status", "data": _status(app)})
        while True:
            try:
                event = await asyncio.wait_for(queue.get(), timeout=20.0)
                await websocket.send_json(event)
            except asyncio.TimeoutError:
                await websocket.send_json({"event": "ping", "data": {}})
    except WebSocketDisconnect:
        pass
    finally:
        hub.unsubscribe(queue)


def _status(app) -> dict[str, Any]:
    data = app.models.status()
    return {
        "loaded_model_id": data["loaded_model_id"],
        "gpu": data["gpu"],
        "active_jobs": app.jobs.active_count(),
    }
