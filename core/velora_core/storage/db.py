"""SQLite storage layer with versioned migrations."""
from __future__ import annotations

import contextlib
import json
import sqlite3
import threading
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterator

MIGRATIONS: list[tuple[int, str]] = [
    (
        1,
        """
        CREATE TABLE IF NOT EXISTS settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS models (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            engine TEXT NOT NULL,
            family TEXT,
            status TEXT NOT NULL DEFAULT 'not_installed',
            path TEXT,
            size_bytes INTEGER DEFAULT 0,
            license TEXT,
            source_url TEXT,
            installed_at TEXT,
            last_loaded_at TEXT,
            meta TEXT NOT NULL DEFAULT '{}'
        );

        CREATE TABLE IF NOT EXISTS voices (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            kind TEXT NOT NULL DEFAULT 'reference',
            language TEXT DEFAULT 'en',
            description TEXT DEFAULT '',
            reference_path TEXT,
            reference_duration REAL DEFAULT 0,
            sample_rate INTEGER DEFAULT 0,
            snr_db REAL,
            loudness_lufs REAL,
            clipping_pct REAL,
            validation_status TEXT DEFAULT 'unverified',
            validation_message TEXT DEFAULT '',
            model_id TEXT,
            tags TEXT NOT NULL DEFAULT '[]',
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS voice_references (
            id TEXT PRIMARY KEY,
            voice_id TEXT NOT NULL REFERENCES voices(id) ON DELETE CASCADE,
            path TEXT NOT NULL,
            duration REAL DEFAULT 0,
            sample_rate INTEGER DEFAULT 0,
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS projects (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            kind TEXT NOT NULL DEFAULT 'dialogue',
            description TEXT DEFAULT '',
            meta TEXT NOT NULL DEFAULT '{}',
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS characters (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
            name TEXT NOT NULL,
            voice_id TEXT,
            color TEXT DEFAULT '#7B6CF6',
            notes TEXT DEFAULT '',
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS scenes (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
            title TEXT NOT NULL,
            position INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS dialogue_lines (
            id TEXT PRIMARY KEY,
            scene_id TEXT NOT NULL REFERENCES scenes(id) ON DELETE CASCADE,
            position INTEGER NOT NULL DEFAULT 0,
            character_id TEXT REFERENCES characters(id) ON DELETE SET NULL,
            voice_id TEXT,
            text TEXT NOT NULL DEFAULT '',
            emotion TEXT NOT NULL DEFAULT 'neutral',
            instruction TEXT DEFAULT '',
            audio_asset_id TEXT,
            duration REAL DEFAULT 0,
            status TEXT NOT NULL DEFAULT 'draft',
            updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS generation_jobs (
            id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'queued',
            progress REAL NOT NULL DEFAULT 0,
            message TEXT DEFAULT '',
            params TEXT NOT NULL DEFAULT '{}',
            result TEXT NOT NULL DEFAULT '{}',
            error TEXT,
            created_at TEXT NOT NULL,
            started_at TEXT,
            finished_at TEXT
        );

        CREATE TABLE IF NOT EXISTS audio_assets (
            id TEXT PRIMARY KEY,
            path TEXT NOT NULL,
            filename TEXT NOT NULL,
            media_type TEXT DEFAULT 'audio/wav',
            duration REAL DEFAULT 0,
            sample_rate INTEGER DEFAULT 0,
            channels INTEGER DEFAULT 1,
            size_bytes INTEGER DEFAULT 0,
            source TEXT DEFAULT '',
            job_id TEXT,
            meta TEXT NOT NULL DEFAULT '{}',
            created_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS dubbing_jobs (
            id TEXT PRIMARY KEY,
            source_path TEXT NOT NULL,
            title TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'imported',
            source_language TEXT,
            target_language TEXT DEFAULT 'es',
            current_step TEXT DEFAULT '',
            error TEXT,
            meta TEXT NOT NULL DEFAULT '{}',
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS dubbing_segments (
            id TEXT PRIMARY KEY,
            dubbing_id TEXT NOT NULL REFERENCES dubbing_jobs(id) ON DELETE CASCADE,
            position INTEGER NOT NULL DEFAULT 0,
            start REAL NOT NULL DEFAULT 0,
            "end" REAL NOT NULL DEFAULT 0,
            speaker TEXT DEFAULT 'Speaker 1',
            character_name TEXT DEFAULT '',
            voice_id TEXT,
            source_text TEXT DEFAULT '',
            translated_text TEXT DEFAULT '',
            emotion TEXT DEFAULT 'neutral',
            instruction TEXT DEFAULT '',
            status TEXT NOT NULL DEFAULT 'pending',
            audio_asset_id TEXT,
            generated_duration REAL DEFAULT 0,
            meta TEXT NOT NULL DEFAULT '{}'
        );

        CREATE TABLE IF NOT EXISTS api_keys (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            prefix TEXT NOT NULL,
            key_hash TEXT NOT NULL,
            salt TEXT NOT NULL,
            created_at TEXT NOT NULL,
            last_used_at TEXT,
            revoked_at TEXT
        );

        CREATE TABLE IF NOT EXISTS request_logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ts TEXT NOT NULL,
            method TEXT NOT NULL,
            path TEXT NOT NULL,
            status INTEGER NOT NULL,
            latency_ms REAL NOT NULL,
            client TEXT DEFAULT ''
        );

        CREATE INDEX IF NOT EXISTS idx_jobs_status ON generation_jobs(status);
        CREATE INDEX IF NOT EXISTS idx_lines_scene ON dialogue_lines(scene_id, position);
        CREATE INDEX IF NOT EXISTS idx_segments_dub ON dubbing_segments(dubbing_id, position);
        """,
    ),
]


def utcnow() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def new_id(prefix: str) -> str:
    return f"{prefix}_{uuid.uuid4().hex[:16]}"


class Database:
    """Thread-safe SQLite wrapper. A fresh connection is opened per operation."""

    def __init__(self, path: Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()
        self.migrate()

    def connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(str(self.path), timeout=30, isolation_level=None)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON")
        conn.execute("PRAGMA journal_mode = WAL")
        return conn

    @contextlib.contextmanager
    def session(self) -> Iterator[sqlite3.Connection]:
        conn = self.connect()
        try:
            yield conn
        finally:
            conn.close()

    def migrate(self) -> None:
        with self._lock, self.session() as conn:
            current = conn.execute("PRAGMA user_version").fetchone()[0]
            for version, sql in MIGRATIONS:
                if version > current:
                    conn.executescript(sql)
                    conn.execute(f"PRAGMA user_version = {version}")
            self.version = max(current, MIGRATIONS[-1][0])

    # --- low level helpers -------------------------------------------------
    def execute(self, sql: str, params: tuple | dict = ()) -> None:
        with self._lock, self.session() as conn:
            conn.execute(sql, params)

    def query(self, sql: str, params: tuple | dict = ()) -> list[dict[str, Any]]:
        with self.session() as conn:
            return [dict(row) for row in conn.execute(sql, params).fetchall()]

    def query_one(self, sql: str, params: tuple | dict = ()) -> dict[str, Any] | None:
        with self.session() as conn:
            row = conn.execute(sql, params).fetchone()
            return dict(row) if row else None

    def insert(self, table: str, data: dict[str, Any]) -> dict[str, Any]:
        data = dict(data)
        for key, value in list(data.items()):
            if isinstance(value, (list, dict)):
                data[key] = json.dumps(value)
        cols = ", ".join(f'"{k}"' for k in data)
        marks = ", ".join("?" for _ in data)
        with self._lock, self.session() as conn:
            conn.execute(f"INSERT INTO {table} ({cols}) VALUES ({marks})", tuple(data.values()))
        return data

    def update(self, table: str, row_id: str, data: dict[str, Any], id_col: str = "id") -> None:
        data = dict(data)
        if not data:
            return
        for key, value in list(data.items()):
            if isinstance(value, (list, dict)):
                data[key] = json.dumps(value)
        sets = ", ".join(f'"{k}" = ?' for k in data)
        with self._lock, self.session() as conn:
            conn.execute(f"UPDATE {table} SET {sets} WHERE {id_col} = ?", (*data.values(), row_id))

    def delete(self, table: str, row_id: str, id_col: str = "id") -> int:
        with self._lock, self.session() as conn:
            cur = conn.execute(f"DELETE FROM {table} WHERE {id_col} = ?", (row_id,))
            return cur.rowcount

    # --- settings ----------------------------------------------------------
    def get_setting(self, key: str, default: Any = None) -> Any:
        row = self.query_one("SELECT value FROM settings WHERE key = ?", (key,))
        if not row:
            return default
        try:
            return json.loads(row["value"])
        except json.JSONDecodeError:
            return row["value"]

    def set_setting(self, key: str, value: Any) -> None:
        with self._lock, self.session() as conn:
            conn.execute(
                "INSERT INTO settings(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                (key, json.dumps(value)),
            )
