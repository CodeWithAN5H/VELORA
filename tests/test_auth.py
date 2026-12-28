"""Authentication tests: auto / required / off modes and API key lifecycle."""
from __future__ import annotations


def test_auto_mode_open_then_key_required(client) -> None:
    # No keys exist: localhost calls work without a key.
    assert client.get("/v1/voices").status_code == 200

    created = client.post("/v1/keys", json={"name": "pytest key"})
    assert created.status_code == 201
    data = created.json()
    secret = data.get("secret") or data.get("key")
    assert secret and secret.startswith("vlr_")
    assert data["prefix"] in secret
    assert "notice" in data
    key_id = data["id"]

    # Once an active key exists, protected routes need it.
    denied = client.get("/v1/voices")
    assert denied.status_code == 401
    assert denied.json()["error"]["code"] == "auth_error"
    assert client.get("/v1/health").status_code == 200  # health stays open

    assert client.get("/v1/voices", headers={"X-API-Key": secret}).status_code == 200
    assert client.get("/v1/voices", headers={"Authorization": f"Bearer {secret}"}).status_code == 200
    assert client.get("/v1/voices", headers={"X-API-Key": "vlr_wrong"}).status_code == 401

    # Listing keys never leaks the secret.
    listing = client.get("/v1/keys", headers={"X-API-Key": secret}).json()
    assert len(listing) == 1
    assert listing[0]["id"] == key_id
    assert listing[0]["active"] is True
    assert "secret" not in listing[0] and "hash" not in listing[0]

    revoked = client.post(f"/v1/keys/{key_id}/revoke", headers={"X-API-Key": secret}).json()
    assert revoked["revoked"] is True
    # No active keys remain: localhost is open again.
    assert client.get("/v1/voices").status_code == 200


def test_required_mode_bootstrap_and_key_enforcement(tmp_path) -> None:
    from fastapi.testclient import TestClient

    from velora_core.config import AppSettings
    from velora_core.context import VeloraApp
    from velora_api.app import create_app

    app = VeloraApp(AppSettings(home=str(tmp_path / "req-home"), auth_mode="required", log_level="WARNING"))
    try:
        with TestClient(create_app(app.settings, app)) as client:
            assert client.get("/v1/status").status_code == 401
            assert client.get("/v1/health").json()["auth_required"] is True

            # Bootstrap: first key can be created from localhost when none exists.
            created = client.post("/v1/keys", json={"name": "bootstrap"})
            assert created.status_code == 201
            secret = created.json()["key"]
            assert client.get("/v1/status", headers={"X-API-Key": secret}).status_code == 200
            # A second key cannot be created without the key.
            assert client.post("/v1/keys", json={"name": "second"}).status_code == 401
            # Even after revoking, required mode still refuses open access.
            key_id = created.json()["id"]
            client.post(f"/v1/keys/{key_id}/revoke", headers={"X-API-Key": secret})
            assert client.get("/v1/status").status_code == 401
    finally:
        app.shutdown()


def test_off_mode_never_requires_key(tmp_path) -> None:
    from fastapi.testclient import TestClient

    from velora_core.config import AppSettings
    from velora_core.context import VeloraApp
    from velora_api.app import create_app

    app = VeloraApp(AppSettings(home=str(tmp_path / "off-home"), auth_mode="off", log_level="WARNING"))
    try:
        with TestClient(create_app(app.settings, app)) as client:
            created = client.post("/v1/keys", json={"name": "ignored"}).json()
            assert created["key"]
            assert client.get("/v1/voices").status_code == 200
            assert client.get("/v1/status").json()["auth_required"] is False
    finally:
        app.shutdown()
