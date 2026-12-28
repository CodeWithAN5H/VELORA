"""SDK, CLI and MCP integration tests against a real running VELORA server."""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

from conftest import make_wav


def test_sdk_against_live_server(live_server, tmp_path: Path) -> None:
    from velora import ApiError, VeloraClient, VeloraError

    url = live_server["url"]
    with VeloraClient(url) as client:
        health = client.health()
        assert health["status"] == "ok"
        status = client.status()
        assert status["home"] == str(live_server["home"])

        models = client.models.list()
        piper = next(m for m in models if m["id"] == "piper-en-us-lessac-medium")
        assert piper["installed"] is False
        assert client.models.status()["loaded_model"] is None

        ref = tmp_path / "ref.wav"
        ref.write_bytes(make_wav(seconds=3.0))
        voice = client.voices.import_reference(ref, "SDK Voice")
        assert voice["id"].startswith("voice_")
        assert len(client.voices.list()) == 1
        assert client.voices.get(voice["id"])["name"] == "SDK Voice"

        project = client.projects.create("SDK Project")
        assert project["id"].startswith("proj_")
        assert len(client.projects.list()) == 1

        # Sync speech without an installed model: clean API error, no fake audio.
        try:
            client.speech.speak(input="Hello", voice="en_US-lessac-medium", model="piper-en-us-lessac-medium")
        except ApiError as exc:
            assert exc.status in (400, 404, 409, 503)
            assert exc.code and exc.code != "api_error"
        else:
            raise AssertionError("expected an ApiError when no model is installed")

        # Invalid asset id raises a structured ApiError with a hint-friendly message.
        try:
            client.assets.info("asset_missing")
        except ApiError as exc:
            assert exc.status == 404
            assert exc.code == "not_found"
        else:
            raise AssertionError("expected 404")

    with VeloraClient("http://127.0.0.1:9") as dead:
        try:
            dead.health()
        except VeloraError as exc:
            assert "Cannot reach VELORA" in str(exc)
        else:
            raise AssertionError("expected connection error")


def test_cli_status_models_and_error_exit(live_server) -> None:
    url = live_server["url"]
    env = {**os.environ, "VELORA_API_URL": url}
    env.pop("VELORA_API_KEY", None)

    status = subprocess.run([sys.executable, "-m", "velora_cli.main", "status"], capture_output=True, text=True, env=env, timeout=60)
    assert status.returncode == 0, status.stderr
    assert "VELORA" in status.stdout and "Health: ok" in status.stdout
    assert "API " + url in status.stdout

    models = subprocess.run([sys.executable, "-m", "velora_cli.main", "--json", "models", "list"], capture_output=True, text=True, env=env, timeout=60)
    assert models.returncode == 0, models.stderr
    data = json.loads(models.stdout)
    assert any(m["id"] == "piper-en-us-lessac-medium" for m in data)

    missing = subprocess.run([sys.executable, "-m", "velora_cli.main", "--url", "http://127.0.0.1:9", "status"], capture_output=True, text=True, env=env, timeout=60)
    assert missing.returncode == 1
    assert "Error" in missing.stderr


def test_mcp_stdio_initialize_list_and_call(live_server) -> None:
    url = live_server["url"]
    env = {**os.environ, "VELORA_API_URL": url}
    env.pop("VELORA_API_KEY", None)
    requests = [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "pytest", "version": "1"}}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
        {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "list_models", "arguments": {}}},
        {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "get_model_status", "arguments": {}}},
        {"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "no_such_tool", "arguments": {}}},
        {"jsonrpc": "2.0", "id": 6, "method": "ping"},
    ]
    payload = "\n".join(json.dumps(r) for r in requests) + "\n"
    proc = subprocess.run(
        [sys.executable, "-m", "velora_mcp.server"],
        input=payload,
        capture_output=True,
        text=True,
        env=env,
        timeout=90,
    )
    assert proc.returncode == 0, proc.stderr
    responses = {r["id"]: r for r in (json.loads(line) for line in proc.stdout.splitlines() if line.strip())}
    assert set(responses.keys()) == {1, 2, 3, 4, 5, 6}

    init = responses[1]["result"]
    assert init["serverInfo"]["name"] == "velora"
    assert init["protocolVersion"] == "2024-11-05"
    assert "tools" in init["capabilities"]

    tools = {t["name"]: t for t in responses[2]["result"]["tools"]}
    for expected in ("list_models", "get_model_status", "load_model", "unload_model", "list_voices", "get_voice", "generate_speech", "get_generation_job", "cancel_generation_job", "list_projects", "create_dubbing_job", "get_dubbing_job"):
        assert expected in tools, expected
    for tool in tools.values():
        assert tool["description"] and tool["inputSchema"]["type"] == "object"

    call = responses[3]["result"]
    assert call["isError"] is False
    models = json.loads(call["content"][0]["text"])
    assert any(m["id"] == "voxcpm2" for m in models)

    status_call = responses[4]["result"]
    assert status_call["isError"] is False
    assert "gpu" in json.loads(status_call["content"][0]["text"])

    assert "error" in responses[5] and responses[5]["error"]["code"] == -32602
    assert responses[6]["result"] == {}
