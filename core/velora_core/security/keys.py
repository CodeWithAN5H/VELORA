"""Local API key management. Only salted hashes are stored."""
from __future__ import annotations

import hashlib
import hmac
import secrets
from typing import Any

from ..storage.db import Database, new_id, utcnow

KEY_PREFIX = "vlr"
PBKDF2_ROUNDS = 120_000


def _hash_key(secret: str, salt: str) -> str:
    return hashlib.pbkdf2_hmac("sha256", secret.encode("utf-8"), bytes.fromhex(salt), PBKDF2_ROUNDS).hex()


class ApiKeyManager:
    def __init__(self, db: Database):
        self.db = db

    def create(self, name: str) -> dict[str, Any]:
        key_id = new_id("key")
        salt = secrets.token_hex(16)
        raw_secret = secrets.token_urlsafe(32)
        prefix = f"{KEY_PREFIX}_{key_id.split('_', 1)[1][:6]}"
        token = f"{prefix}_{raw_secret}"
        self.db.insert(
            "api_keys",
            {
                "id": key_id,
                "name": name.strip() or "Unnamed key",
                "prefix": prefix,
                "key_hash": _hash_key(raw_secret, salt),
                "salt": salt,
                "created_at": utcnow(),
                "last_used_at": None,
                "revoked_at": None,
            },
        )
        # The plaintext token is returned exactly once and never stored or logged.
        return {"id": key_id, "name": name, "prefix": prefix, "key": token, "created_at": utcnow()}

    def list(self) -> list[dict[str, Any]]:
        rows = self.db.query(
            "SELECT id, name, prefix, created_at, last_used_at, revoked_at FROM api_keys ORDER BY created_at DESC"
        )
        for row in rows:
            row["active"] = row["revoked_at"] is None
        return rows

    def revoke(self, key_id: str) -> bool:
        if not self.db.query_one("SELECT id FROM api_keys WHERE id = ?", (key_id,)):
            return False
        self.db.update("api_keys", key_id, {"revoked_at": utcnow()})
        return True

    def delete(self, key_id: str) -> bool:
        return self.db.delete("api_keys", key_id) > 0

    def has_active_keys(self) -> bool:
        return bool(self.db.query_one("SELECT id FROM api_keys WHERE revoked_at IS NULL LIMIT 1"))

    def verify(self, token: str) -> dict[str, Any] | None:
        if not token or token.count("_") < 2:
            return None
        parts = token.split("_", 2)
        prefix = "_".join(parts[:2])
        secret = parts[2]
        row = self.db.query_one("SELECT * FROM api_keys WHERE prefix = ? AND revoked_at IS NULL", (prefix,))
        if not row:
            return None
        if hmac.compare_digest(_hash_key(secret, row["salt"]), row["key_hash"]):
            self.db.update("api_keys", row["id"], {"last_used_at": utcnow()})
            return {"id": row["id"], "name": row["name"], "prefix": row["prefix"]}
        return None
