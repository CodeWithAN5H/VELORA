"""End-to-end speech generation with the real Piper ONNX engine (CPU, offline).

These tests need the Piper voice files. They reuse the model already downloaded
by ``scripts/smoke_test.py`` into ``.smoke-home/models/piper-en-us-lessac-medium``
(override with VELORA_TEST_PIPER_MODEL_DIR). If the files are missing the tests
are skipped with a clear message instead of downloading 63 MB.
"""
from __future__ import annotations

import io
import os
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

import numpy as np
import pytest
import soundfile as sf

from conftest import make_wav, wait_job_http

REPO = Path(__file__).resolve().parents[1]
MODEL_ID = "piper-en-us-lessac-medium"
DEFAULT_MODEL_DIR = REPO / ".smoke-home" / "models" / MODEL_ID


def _model_source() -> Path:
    return Path(os.environ.get("VELORA_TEST_PIPER_MODEL_DIR", str(DEFAULT_MODEL_DIR)))


def _piper_ready() -> bool:
    try:
        import piper  # noqa: F401
    except Exception:
        return False
    src = _model_source()
    return src.exists() and any(src.glob("*.onnx")) and any(src.glob("*.onnx.json"))


pytestmark = pytest.mark.skipif(
    not _piper_ready(),
    reason="Piper voice model not available locally (run scripts/smoke_test.py first)",
)


@pytest.fixture
def piper_home(tmp_path: Path) -> Path:
    home = tmp_path / "piper-home"
    target = home / "models" / MODEL_ID
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copytree(_model_source(), target)
    return home


@pytest.fixture
def piper_client(piper_home: Path):
    from fastapi.testclient import TestClient

    from velora_core.config import AppSettings
    from velora_core.context import VeloraApp
    from velora_api.app import create_app

    settings = AppSettings(home=str(piper_home), log_level="WARNING")
    app = VeloraApp(settings)
    try:
        with TestClient(create_app(settings, app)) as client:
            yield client, app
    finally:
        app.shutdown()


def _decode_audio(content: bytes) -> tuple[np.ndarray, int]:
    data, sr = sf.read(io.BytesIO(content), dtype="float32", always_2d=False)
    return data, sr


def test_model_listing_and_load_unload(piper_client) -> None:
    client, app = piper_client
    models = client.get("/v1/models").json()
    piper = next(m for m in models if m["id"] == MODEL_ID)
    assert piper["installed"] is True
    assert piper["environment_ready"] is True
    assert piper["status"] == "installed"
    assert piper["installed_size_bytes"] > 50 * 1024 * 1024
    caps = piper["capabilities"]
    assert caps["supports_text_to_speech"] is True
    assert caps["supports_zero_shot_cloning"] is False
    assert caps["supports_emotion_control"] is False

    loaded = client.post("/v1/models/load", json={"model_id": MODEL_ID, "device": "cpu"})
    assert loaded.status_code == 200, loaded.text
    assert loaded.json()["id"] == MODEL_ID
    assert client.get("/v1/models/status").json()["loaded_model"]["id"] == MODEL_ID

    # Honest refusal: VoxCPM2 needs torch + weights that are not installed here.
    vox = client.post("/v1/models/load", json={"model_id": "voxcpm2", "device": "auto"})
    assert vox.status_code in (400, 409, 503)
    err = vox.json()["error"]
    assert err["code"] in {"engine_unavailable", "model_not_installed", "model_load_error", "capability_error"}
    assert err["message"]

    unknown = client.post("/v1/models/load", json={"model_id": "does-not-exist"})
    assert unknown.status_code == 404
    assert unknown.json()["error"]["code"] == "model_not_found"

    # The Piper model is still loaded after the failed attempts.
    assert client.get("/v1/models/status").json()["loaded_model"]["id"] == MODEL_ID
    assert client.post("/v1/models/unload").status_code == 200
    assert client.get("/v1/models/status").json()["loaded_model"] is None


def test_job_generation_mastering_export_and_history(piper_client, tmp_path: Path) -> None:
    client, _app = piper_client
    submit = client.post(
        "/v1/jobs",
        json={
            "kind": "speech",
            "params": {
                "text": "Hello from VELORA. This is a real offline test.",
                "model_id": MODEL_ID,
                "language": "en",
                "emotion": "neutral",
                "pace": 1.0,
                "auto_master": True,
                "trim_silence": True,
            },
        },
    )
    assert submit.status_code == 202, submit.text
    job = wait_job_http(client, submit.json()["id"], timeout=120)
    assert job["status"] == "completed", job
    result = job["result"]
    asset_id = result["id"]
    assert asset_id.startswith("asset_")
    assert result["duration"] > 1.0
    assert result.get("rtf", 0) > 0

    info = client.get(f"/v1/assets/{asset_id}/info").json()
    assert info["id"] == asset_id
    assert info["source"] == "generate"
    assert info["duration"] == pytest.approx(result["duration"], abs=0.01)
    assert info["meta"]["model_id"] == MODEL_ID

    audio = client.get(f"/v1/assets/{asset_id}")
    assert audio.status_code == 200
    samples, sr = _decode_audio(audio.content)
    assert sr == 48000  # auto-mastered
    assert abs(len(samples) / sr - result["duration"]) < 0.05
    peak = float(np.max(np.abs(samples)))
    assert 0.05 < peak <= 1.0

    peaks = client.get(f"/v1/assets/{asset_id}/waveform").json()["peaks"]
    assert 16 <= len(peaks) <= 800 and max(peaks) > 0.1

    # Job audio endpoint returns the same file.
    job_audio = client.get(f"/v1/jobs/{job['id']}/audio")
    assert job_audio.status_code == 200 and job_audio.content[:4] == b"RIFF"

    # History includes the take.
    history = client.get("/v1/history").json()
    assert any(h["id"] == asset_id for h in history)

    # Export to FLAC via FFmpeg.
    exported = client.post(f"/v1/assets/{asset_id}/export", json={"format": "flac"})
    assert exported.status_code == 201, exported.text
    exp_id = exported.json()["id"]
    flac = client.get(f"/v1/assets/{exp_id}")
    assert flac.status_code == 200 and flac.content[:4] == b"fLaC"
    client.delete(f"/v1/assets/{exp_id}")
    assert client.get(f"/v1/assets/{exp_id}").status_code == 404

    # Deleting the take removes it from history.
    assert client.delete(f"/v1/assets/{asset_id}").status_code == 200
    assert all(h["id"] != asset_id for h in client.get("/v1/history").json())


def test_openai_compatible_speech_sync_and_async(piper_client) -> None:
    client, _app = piper_client
    sync = client.post(
        "/v1/audio/speech",
        json={"model": MODEL_ID, "input": "OpenAI compatible call.", "response_format": "wav"},
    )
    assert sync.status_code == 200, sync.text
    assert sync.headers["content-type"].startswith("audio/")
    assert sync.content[:4] == b"RIFF"
    asset_id = sync.headers["X-Velora-Asset-Id"]
    assert asset_id.startswith("asset_")
    assert float(sync.headers["X-Velora-Duration"]) > 0.5

    mp3 = client.post(
        "/v1/audio/speech",
        json={"model": MODEL_ID, "input": "Short mp3 reply.", "response_format": "mp3"},
    )
    assert mp3.status_code == 200, mp3.text
    assert len(mp3.content) > 500 and mp3.content[:4] != b"RIFF"

    async_call = client.post(
        "/v1/audio/speech",
        json={"model": MODEL_ID, "input": "Async reply.", "async_mode": True},
    )
    assert async_call.status_code == 202
    job = wait_job_http(client, async_call.json()["id"], timeout=120)
    assert job["status"] == "completed", job
    assert job["result"]["id"].startswith("asset_")

    bad = client.post("/v1/audio/speech", json={"model": MODEL_ID, "input": "  "})
    assert bad.status_code in (400, 422)
    assert bad.json()["error"]["code"] == "validation_error"

    bad_format = client.post("/v1/audio/speech", json={"model": MODEL_ID, "input": "Hi", "response_format": "aiff"})
    assert bad_format.status_code in (400, 422)
    assert bad_format.json()["error"]["code"] == "validation_error"

    unknown_voice = client.post("/v1/audio/speech", json={"model": MODEL_ID, "input": "Hi", "voice": "no_such_voice"})
    assert unknown_voice.status_code in (400, 404, 422)


def _longest_silence_ms(samples: np.ndarray, sr: int) -> float:
    quiet = np.abs(samples) < 1e-4
    best = 0
    run = 0
    for value in quiet:
        run = run + 1 if value else 0
        if run > best:
            best = run
    return 1000.0 * best / sr


def test_pause_between_segments_is_inserted(piper_client) -> None:
    """Request pause_ms sets the real inserted gap between plain segments (Piper is stochastic, so measure the gap)."""
    client, _app = piper_client
    # An emotion cue splits the text into two segments without an explicit pause,
    # so the request's pause_ms defines the inserted gap between them.
    text = "First part of the line. [calm] Second part follows."

    def longest_gap_ms(pause_ms: int) -> float:
        submit = client.post(
            "/v1/jobs",
            json={
                "kind": "speech",
                "params": {
                    "text": text,
                    "model_id": MODEL_ID,
                    "pause_ms": pause_ms,
                    "trim_silence": False,
                    "auto_master": False,
                },
            },
        )
        assert submit.status_code == 202, submit.text
        job = wait_job_http(client, submit.json()["id"], timeout=120)
        assert job["status"] == "completed", job
        audio = client.get(f"/v1/assets/{job['result']['id']}")
        samples, sr = _decode_audio(audio.content)
        return _longest_silence_ms(samples if samples.ndim == 1 else samples.mean(axis=1), sr)

    medium_gap = longest_gap_ms(1000)
    long_gap = longest_gap_ms(1800)
    assert 900 <= medium_gap <= 1150, medium_gap
    assert 1700 <= long_gap <= 1950, long_gap


def test_cli_generate_with_piper(piper_home: Path, tmp_path: Path) -> None:
    import httpx
    import uvicorn
    from velora_api.app import create_app

    from velora_core.config import AppSettings

    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    application = create_app(AppSettings(home=str(piper_home), log_level="WARNING"))
    server = uvicorn.Server(uvicorn.Config(application, host="127.0.0.1", port=port, log_level="warning"))
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()
    url = f"http://127.0.0.1:{port}"
    deadline = time.time() + 25
    while time.time() < deadline:
        try:
            if httpx.get(url + "/v1/health", timeout=1.0).status_code == 200:
                break
        except httpx.HTTPError:
            pass
        time.sleep(0.1)
    else:
        server.should_exit = True
        raise RuntimeError("server did not start")

    try:
        output = tmp_path / "cli_out.wav"
        env = {**os.environ, "VELORA_API_URL": url}
        env.pop("VELORA_API_KEY", None)
        gen = subprocess.run(
            [
                sys.executable, "-m", "velora_cli.main", "--json", "generate",
                "--text", "Command line generation works.",
                "--model", MODEL_ID,
                "--language", "en",
                "--output", str(output),
                "--timeout", "180",
            ],
            capture_output=True,
            text=True,
            env=env,
            timeout=240,
        )
        assert gen.returncode == 0, gen.stderr
        payload = __import__("json").loads(gen.stdout)
        assert payload["output"] == str(output) or payload.get("asset_id", "").startswith("asset_")
        assert output.exists() and output.read_bytes()[:4] == b"RIFF"

        jobs = subprocess.run([sys.executable, "-m", "velora_cli.main", "--json", "jobs", "list"], capture_output=True, text=True, env=env, timeout=60)
        assert jobs.returncode == 0, jobs.stderr
        listed = __import__("json").loads(jobs.stdout)
        assert any(j["status"] == "completed" for j in listed)
    finally:
        server.should_exit = True
        thread.join(timeout=10)


def test_dubbing_generate_with_piper_uses_default_voice(piper_client) -> None:
    """Dubbing works on a non-cloning model: no voice profile is required and the
    segment meta records that no cloned voice was applied."""
    client, _app = piper_client
    files = {"file": ("clip.wav", make_wav(seconds=1.5), "audio/wav")}
    imported = client.post("/v1/dubbing/jobs", files=files, data={"target_language": "en"})
    assert imported.status_code == 201, imported.text
    did = imported.json()["id"]
    seg = client.post(
        f"/v1/dubbing/jobs/{did}/segments",
        json={"start": 0.0, "end": 1.5, "text": "Hello from the dubbing studio.", "speaker": "Speaker 1"},
    ).json()
    seg_id = seg.get("id") or (seg.get("segment") or {}).get("id")
    assert seg_id

    started = client.post(f"/v1/dubbing/jobs/{did}/generate", json={"model_id": MODEL_ID, "auto_fit": False})
    assert started.status_code == 202, started.text
    job = wait_job_http(client, started.json()["id"], timeout=240)
    assert job["status"] == "completed", job
    result = job["result"]
    assert result["errors"] == [], result
    assert len(result["generated"]) == 1
    timing = result["generated"][0]["timing"]
    assert timing["voice_applied"] is False
    assert timing["generated_duration"] > 0.3

    detail = client.get(f"/v1/dubbing/jobs/{did}").json()
    row = next(s for s in detail["segments"] if s["id"] == seg_id)
    assert row["status"] == "ready" and row["audio_asset_id"]

    mix = client.post(f"/v1/dubbing/jobs/{did}/mix", params={"original_gain_db": -12})
    assert mix.status_code == 200, mix.text
    assert mix.json()["status"] == "mixed"

    # Export without the original audio: the soundtrack is the dubbed voice only.
    dub_only = client.post(
        f"/v1/dubbing/jobs/{did}/export",
        json={"original_gain_db": None, "include_subtitles": False, "audio_format": "wav", "filename": "dub_only"},
    )
    assert dub_only.status_code == 201, dub_only.text
    assert dub_only.json()["meta"]["has_video"] is False
