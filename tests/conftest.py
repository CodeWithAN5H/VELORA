"""Shared pytest fixtures for VELORA tests.

Every test gets an isolated VELORA home inside a temp directory, so no user
data, models or assets on the machine are touched.
"""
from __future__ import annotations

import io
import socket
import threading
import time
from pathlib import Path
from typing import Iterator

import numpy as np
import pytest
import soundfile as sf

from velora_core.config import AppSettings
from velora_core.context import VeloraApp


def make_wav(
    seconds: float = 1.2,
    sr: int = 22050,
    freq: float = 220.0,
    gaps: tuple[tuple[float, float], ...] = (),
    amp: float = 0.4,
) -> bytes:
    """Return WAV bytes: a sine tone with optional silent (start, end) second gaps."""
    n = int(seconds * sr)
    t = np.arange(n, dtype=np.float32) / sr
    data = (amp * np.sin(2 * np.pi * freq * t)).astype(np.float32)
    for start, end in gaps:
        data[int(start * sr) : int(end * sr)] = 0.0
    buf = io.BytesIO()
    sf.write(buf, data, sr, format="WAV", subtype="PCM_16")
    return buf.getvalue()


@pytest.fixture
def settings(tmp_path: Path) -> AppSettings:
    return AppSettings(home=str(tmp_path / "home"), auth_mode="auto", log_level="WARNING")


@pytest.fixture
def velora(settings: AppSettings) -> Iterator[VeloraApp]:
    app = VeloraApp(settings)
    yield app
    app.shutdown()


@pytest.fixture
def client(velora: VeloraApp, settings: AppSettings) -> Iterator:
    from fastapi.testclient import TestClient
    from velora_api.app import create_app

    application = create_app(settings, velora)
    with TestClient(application) as test_client:
        yield test_client


def wait_job_http(client, job_id: str, timeout: float = 20.0) -> dict:
    deadline = time.time() + timeout
    job: dict = {}
    while time.time() < deadline:
        job = client.get(f"/v1/jobs/{job_id}").json()
        if job.get("status") in {"completed", "failed", "cancelled"}:
            return job
        time.sleep(0.15)
    raise AssertionError(f"job {job_id} did not finish: {job}")


@pytest.fixture
def live_server(tmp_path: Path) -> Iterator[dict]:
    """Run the real API on a free localhost port in a background thread."""
    import httpx
    import uvicorn
    from velora_api.app import create_app

    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    home = tmp_path / "live-home"
    application = create_app(AppSettings(home=str(home), log_level="WARNING"))
    server = uvicorn.Server(uvicorn.Config(application, host="127.0.0.1", port=port, log_level="warning"))
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()
    url = f"http://127.0.0.1:{port}"
    deadline = time.time() + 25
    while time.time() < deadline:
        if server.started:
            try:
                if httpx.get(url + "/v1/health", timeout=1.0).status_code == 200:
                    break
            except httpx.HTTPError:
                pass
        time.sleep(0.1)
    else:
        raise RuntimeError("live VELORA server did not start in time")
    try:
        yield {"url": url, "home": home, "application": application}
    finally:
        server.should_exit = True
        thread.join(timeout=10)
