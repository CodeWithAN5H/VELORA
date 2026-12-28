"""Shared dependencies for API routes."""
from __future__ import annotations

from typing import Any

from fastapi import Request

from velora_core.context import VeloraApp


def get_app(request: Request) -> VeloraApp:
    return request.app.state.velora


def get_services(request: Request) -> VeloraApp:
    return request.app.state.velora


def jsonable(item: Any) -> Any:
    from fastapi.encoders import jsonable_encoder

    return jsonable_encoder(item)
