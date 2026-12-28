"""Run the VELORA API server: ``python -m velora_api`` or ``velora-api``."""
from __future__ import annotations

import argparse
import os

import uvicorn

from velora_core.config import AppSettings


def main() -> None:
    parser = argparse.ArgumentParser(description="VELORA local API server")
    parser.add_argument("--host", default=None, help="Bind host (default 127.0.0.1)")
    parser.add_argument("--port", type=int, default=None, help="Bind port (default 8765)")
    parser.add_argument("--reload", action="store_true", help="Enable auto-reload for development")
    args = parser.parse_args()
    settings = AppSettings()
    host = args.host or settings.host
    port = args.port or settings.port
    if host not in ("127.0.0.1", "localhost", "::1") and not settings.allow_remote_network:
        raise SystemExit(
            "Refusing to bind to a non-local address without VELORA_ALLOW_REMOTE_NETWORK=true. "
            "VELORA listens on localhost by default."
        )
    # Let the app factory see the actual bind address (developer info, status).
    os.environ["VELORA_HOST"] = host
    os.environ["VELORA_PORT"] = str(port)
    uvicorn.run("velora_api.app:create_app", factory=True, host=host, port=port, reload=args.reload, log_level="info")


if __name__ == "__main__":
    main()
