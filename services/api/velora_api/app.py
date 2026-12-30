"""FastAPI application factory for VELORA."""
from __future__ import annotations

import asyncio
import logging
import threading
import time
from contextlib import asynccontextmanager
from typing import Any

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

from velora_core import APP_NAME, APP_VERSION
from velora_core.config import AppSettings
from velora_core.context import VeloraApp
from velora_core.errors import AuthError, VeloraError
from velora_core.storage.db import utcnow

from .routes import devhub, dubbing, models, projects, speech, system, training, voices, workshop, ws

log = logging.getLogger("velora.api")

OPEN_PATHS = {"/v1/health", "/docs", "/redoc", "/openapi.json", "/docs/oauth2-redirect", "/v1/ws"}
LOCAL_HOSTS = {"127.0.0.1", "::1", "localhost", "testclient"}


class EventHub:
    """Fan-out of job/model events to WebSocket subscribers (safe across threads)."""

    def __init__(self) -> None:
        self._queues: set[asyncio.Queue] = set()
        self._lock = threading.Lock()

    def subscribe(self, loop: asyncio.AbstractEventLoop) -> asyncio.Queue:
        queue: asyncio.Queue = asyncio.Queue(maxsize=200)
        queue._loop_ref = loop  # type: ignore[attr-defined]
        with self._lock:
            self._queues.add(queue)
        return queue

    def unsubscribe(self, queue: asyncio.Queue) -> None:
        with self._lock:
            self._queues.discard(queue)

    def publish(self, event: str, data: dict[str, Any]) -> None:
        payload = {"event": event, "data": data, "ts": utcnow()}
        with self._lock:
            queues = list(self._queues)
        for queue in queues:
            loop = getattr(queue, "_loop_ref", None)
            if loop is None or loop.is_closed():
                continue
            try:
                loop.call_soon_threadsafe(_put_nowait, queue, payload)
            except RuntimeError:
                pass


def _put_nowait(queue: asyncio.Queue, item: dict[str, Any]) -> None:
    try:
        queue.put_nowait(item)
    except asyncio.QueueFull:
        try:
            queue.get_nowait()
            queue.put_nowait(item)
        except Exception:  # noqa: BLE001
            pass


def _extract_key(request: Request) -> str | None:
    key = request.headers.get("x-api-key")
    if key:
        return key.strip()
    auth = request.headers.get("authorization", "")
    if auth.lower().startswith("bearer "):
        return auth[7:].strip()
    return None


def create_app(settings: AppSettings | None = None, velora: VeloraApp | None = None) -> FastAPI:
    settings = settings or AppSettings()
    if settings.host not in LOCAL_HOSTS and not settings.allow_remote_network:
        raise RuntimeError(
            "Refusing to start on a non-local address without VELORA_ALLOW_REMOTE_NETWORK=true."
        )
    velora = velora or VeloraApp(settings)
    hub = EventHub()
    velora.hub = hub  # type: ignore[attr-defined]
    velora.jobs.add_listener(lambda event, payload: hub.publish(event, payload))
    velora.models.add_listener(lambda event, payload: hub.publish(event, payload))

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        log.info("%s %s API ready. Home: %s", APP_NAME, APP_VERSION, velora.home)
        try:
            yield
        finally:
            velora.shutdown()

    app = FastAPI(
        title="VELORA API",
        description=(
            "Local-first AI voice studio API: multilingual TTS, zero-shot voice cloning, expression control, "
            "dialogue production, video dubbing, audio processing and developer integrations."
        ),
        version=APP_VERSION,
        lifespan=lifespan,
    )
    app.state.velora = velora

    # --- middleware --------------------------------------------------------
    @app.middleware("http")
    async def auth_and_logging(request: Request, call_next):
        started = time.perf_counter()
        path = request.url.path
        client_host = request.client.host if request.client else ""
        status_code = 500
        response = None
        try:
            if path.startswith("/v1") and path not in OPEN_PATHS:
                required = _auth_required(velora, client_host)
                # Bootstrap: in "required" mode a local client may create the first key
                # while no active key exists yet (otherwise nobody could ever get in).
                if required and path == "/v1/keys" and request.method == "POST" and client_host in LOCAL_HOSTS and not velora.keys.has_active_keys():
                    required = False
                if required:
                    import asyncio

                    key = _extract_key(request)
                    identity = await asyncio.to_thread(velora.keys.verify, key) if key else None
                    if not identity:
                        response = JSONResponse(
                            status_code=401,
                            content=AuthError(
                                "A valid API key is required for this operation.",
                                hint="Send X-API-Key: <key> or Authorization: Bearer <key>. Create keys in Developer Hub or POST /v1/keys from localhost.",
                            ).to_dict(),
                        )
                        status_code = 401
                if response is None:
                    response = await call_next(request)
                    status_code = response.status_code
            else:
                response = await call_next(request)
                status_code = response.status_code
        finally:
            elapsed_ms = round((time.perf_counter() - started) * 1000, 1)
            if path.startswith("/v1") and path != "/v1/ws" and request.method != "OPTIONS":
                try:
                    velora.db.execute(
                        "INSERT INTO request_logs(ts, method, path, status, latency_ms, client) VALUES (?, ?, ?, ?, ?, ?)",
                        (utcnow(), request.method, path, status_code, elapsed_ms, client_host),
                    )
                except Exception:  # noqa: BLE001
                    log.exception("Could not write request log")
        if response is None:
            response = JSONResponse(status_code=500, content={"error": {"code": "internal_error", "message": "No response"}})
        response.headers["X-Velora-Version"] = APP_VERSION
        return response

    # --- error handlers ----------------------------------------------------
    @app.exception_handler(VeloraError)
    async def velora_error_handler(request: Request, exc: VeloraError):
        return JSONResponse(status_code=exc.status_code, content=exc.to_dict())

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(request: Request, exc: RequestValidationError):
        return JSONResponse(
            status_code=422,
            content={
                "error": {
                    "code": "validation_error",
                    "message": "Request validation failed.",
                    "hint": None,
                    "details": {"errors": exc.errors()},
                }
            },
        )

    @app.exception_handler(StarletteHTTPException)
    async def http_error_handler(request: Request, exc: StarletteHTTPException):
        codes = {404: "not_found", 405: "method_not_allowed", 401: "auth_error", 403: "forbidden"}
        return JSONResponse(
            status_code=exc.status_code,
            content={"error": {"code": codes.get(exc.status_code, "http_error"), "message": str(exc.detail), "hint": None, "details": {}}},
        )

    @app.exception_handler(Exception)
    async def unhandled_error_handler(request: Request, exc: Exception):
        log.exception("Unhandled error on %s %s", request.method, request.url.path)
        return JSONResponse(
            status_code=500,
            content={"error": {"code": "internal_error", "message": f"{type(exc).__name__}: {exc}", "hint": "Check the VELORA API log for details.", "details": {}}},
        )

    # --- routes ------------------------------------------------------------
    app.include_router(system.router)
    app.include_router(models.router)
    app.include_router(voices.router)
    app.include_router(speech.router)
    app.include_router(projects.router)
    app.include_router(dubbing.router)
    app.include_router(workshop.router)
    app.include_router(devhub.router)
    app.include_router(training.router)
    app.include_router(ws.router)
    return app


def _auth_required(velora: VeloraApp, client_host: str) -> bool:
    mode = velora.settings.auth_mode
    if mode == "off":
        return False
    if client_host not in LOCAL_HOSTS and not velora.settings.allow_remote_network:
        # Remote clients were explicitly allowed; they always need a key.
        return True
    if mode == "required":
        return True
    return velora.keys.has_active_keys()
