"""Core API tests: health, status, settings, storage, backups, logs, developer info."""
from __future__ import annotations

from pathlib import Path


def test_health_and_openapi(client) -> None:
    r = client.get("/v1/health")
    assert r.status_code == 200
    body = r.json()
    assert body["status"] == "ok"
    assert body["product"] == "VELORA"
    assert body["version"]
    assert r.headers.get("X-Velora-Version") == body["version"]

    spec = client.get("/openapi.json").json()
    paths = set(spec["paths"].keys())
    for required in ("/v1/health", "/v1/models", "/v1/voices", "/v1/audio/speech", "/v1/jobs", "/v1/projects", "/v1/dubbing/jobs", "/v1/workshop/import", "/v1/keys", "/v1/developer"):
        assert required in paths, required


def test_status_snapshot(client, velora) -> None:
    body = client.get("/v1/status").json()
    assert body["product"] == "VELORA"
    assert body["home"] == str(velora.home)
    assert isinstance(body["ffmpeg_available"], bool)
    assert "gpu" in body["models"]
    assert "storage" in body and "generated" in body["storage"]
    assert body["voice_count"] == 0
    assert body["jobs"]["active"] == 0


def test_settings_prefs_merge_and_validation(client) -> None:
    initial = client.get("/v1/settings").json()
    assert initial["prefs"]["appearance"]["reduced_motion"] is False

    updated = client.put("/v1/settings", json={"prefs": {"appearance": {"reduced_motion": True}}}).json()
    assert updated["prefs"]["appearance"]["reduced_motion"] is True
    # Other keys in the same section and other sections stay untouched.
    assert updated["prefs"]["appearance"]["sidebar_collapsed"] is False
    assert updated["prefs"]["generation"]["auto_master"] is True
    # Unknown sections are ignored, not stored.
    updated = client.put("/v1/settings", json={"prefs": {"nonexistent": {"x": 1}}}).json()
    assert "nonexistent" not in updated["prefs"]

    bad = client.put("/v1/settings", json={"prefs": "not-a-dict"})
    assert bad.status_code == 422
    assert bad.json()["error"]["code"] == "validation_error"


def test_storage_location_override_and_reset(client, velora, tmp_path: Path) -> None:
    custom = tmp_path / "custom-cache"
    r = client.put("/v1/storage", json={"storage": {"cache": str(custom)}})
    assert r.status_code == 200
    assert Path(r.json()["locations"]["cache"]) == custom.resolve()
    assert custom.exists()

    status = client.get("/v1/status").json()
    assert Path(status["storage"]["cache"]) == custom.resolve()

    reset = client.put("/v1/storage", json={"storage": {"cache": ""}}).json()
    assert Path(reset["locations"]["cache"]) == (velora.home / "cache").resolve()
    assert "cache" not in reset["overrides"]


def test_error_shapes(client) -> None:
    missing = client.get("/v1/assets/asset_does_not_exist")
    assert missing.status_code == 404
    err = missing.json()["error"]
    assert err["code"] == "not_found"
    assert err["message"]

    not_found = client.get("/v1/definitely-not-a-route")
    assert not_found.status_code == 404
    assert not_found.json()["error"]["code"] == "not_found"


def test_request_logs_and_developer_info(client) -> None:
    client.get("/v1/health")
    client.get("/v1/voices")
    logs = client.get("/v1/logs", params={"limit": 50}).json()
    assert logs, "expected logged requests"
    entry = logs[0]
    for key in ("id", "created_at", "method", "path", "status_code", "duration_ms", "client"):
        assert key in entry
    assert any(log["path"] == "/v1/voices" and log["method"] == "GET" and log["status_code"] == 200 for log in logs)

    cleared = client.delete("/v1/logs").json()
    assert cleared["cleared"] is True
    # The DELETE call itself is logged after the handler runs; earlier entries are gone.
    remaining = client.get("/v1/logs").json()
    assert all(log["path"] == "/v1/logs" for log in remaining)
    assert all(log["path"] != "/v1/voices" for log in remaining)

    dev = client.get("/v1/developer").json()
    assert dev["server"]["api_url"].endswith("/v1")
    assert dev["server"]["docs_url"].endswith("/docs")
    assert "stats" in dev and "requests_logged" in dev["stats"]
    assert "VeloraClient" in dev["sdk"]["snippet"]
    assert "velora status" in dev["cli"]["snippet"]
    assert "generate_speech" in dev["mcp"]["tools"]
    assert dev["mcp"]["config"]["mcpServers"]["velora"]["command"] == "velora-mcp"


def test_backup_create_list_restore(client) -> None:
    client.put("/v1/settings", json={"prefs": {"appearance": {"reduced_motion": False}}})
    created = client.post("/v1/backups", params={"label": "pytest"}).json()
    filename = created["filename"]
    assert filename.startswith("velora-backup-") and filename.endswith("-pytest.zip")
    assert created["size_bytes"] > 0

    listed = client.get("/v1/backups").json()
    item = next(b for b in listed if b["filename"] == filename)
    assert item["size_bytes"] == created["size_bytes"]
    assert item["created_at"]

    # Change a setting after the backup, then restore and confirm it reverts.
    client.put("/v1/settings", json={"prefs": {"appearance": {"reduced_motion": True}}})
    assert client.get("/v1/settings").json()["prefs"]["appearance"]["reduced_motion"] is True
    restored = client.post(f"/v1/backups/{filename}/restore").json()
    assert restored["restored"] == filename
    assert restored["safety_backup"]
    assert client.get("/v1/settings").json()["prefs"]["appearance"]["reduced_motion"] is False

    missing = client.post("/v1/backups/velora-backup-nope.zip/restore")
    assert missing.status_code == 404


def test_emotion_presets_and_expression_controls(client) -> None:
    emotions = client.get("/v1/emotions").json()
    ids = {e["id"] for e in emotions}
    assert {"neutral", "calm", "happy", "sad", "angry", "fearful", "whispering", "dramatic", "sarcastic"} <= ids
    for e in emotions:
        assert e["name"] and "description" in e

    piper = client.get("/v1/expression/controls", params={"model_id": "piper-en-us-lessac-medium"}).json()
    assert piper["model_id"] == "piper-en-us-lessac-medium"
    assert piper["controls"]["emotion_control"] is False
    assert piper["controls"]["zero_shot_cloning"] is False
    assert piper["controls"]["voice_design"] is False

    vox = client.get("/v1/expression/controls", params={"model_id": "voxcpm2"}).json()
    assert vox["controls"]["emotion_control"] is True
    assert vox["controls"]["style_instructions"] is True
    assert vox["controls"]["zero_shot_cloning"] is True
