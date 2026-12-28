"""Application configuration and storage path management for VELORA."""
from __future__ import annotations

import os
import sys
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

APP_NAME = "VELORA"
APP_VERSION = "0.1.0"
API_PREFIX = "/v1"

STORAGE_CATEGORIES = (
    "database",
    "models",
    "voices",
    "projects",
    "generated",
    "cache",
    "logs",
    "backups",
    "media",
)


def default_home() -> Path:
    """Return the default local-first storage root for the current OS."""
    env = os.environ.get("VELORA_HOME")
    if env:
        return Path(env).expanduser().resolve()
    if sys.platform == "win32":
        base = os.environ.get("LOCALAPPDATA") or str(Path.home() / "AppData" / "Local")
        return (Path(base) / APP_NAME).resolve()
    if sys.platform == "darwin":
        return (Path.home() / "Library" / "Application Support" / APP_NAME).resolve()
    xdg = os.environ.get("XDG_DATA_HOME")
    base = Path(xdg) if xdg else Path.home() / ".local" / "share"
    return (base / "velora").resolve()


class AppSettings(BaseSettings):
    """Runtime settings. Environment variables use the VELORA_ prefix."""

    model_config = SettingsConfigDict(env_prefix="VELORA_", extra="ignore")

    host: str = "127.0.0.1"
    port: int = 8765
    home: str | None = None
    # auto: require an API key only when at least one active key exists (localhost stays usable).
    # required: always require an API key for protected routes.
    # off: no authentication (local development only).
    auth_mode: str = "auto"
    allow_remote_network: bool = False
    log_level: str = "INFO"
    max_queue_size: int = 4
    ffmpeg_bin: str | None = None
    ffprobe_bin: str | None = None

    @property
    def home_path(self) -> Path:
        return Path(self.home).expanduser().resolve() if self.home else default_home()

    @property
    def ffmpeg(self) -> str:
        return self.ffmpeg_bin or os.environ.get("VELORA_FFMPEG") or "ffmpeg"

    @property
    def ffprobe(self) -> str:
        return self.ffprobe_bin or os.environ.get("VELORA_FFPROBE") or "ffprobe"


class StorageManager:
    """Resolves every storage category to a directory.

    Category overrides are stored in the SQLite settings table (key ``storage.<category>``)
    and loaded on startup. Paths never change silently: moving a category keeps
    existing file references valid because the database stores paths relative to the
    category directory.
    """

    def __init__(self, home: Path, overrides: dict[str, str] | None = None):
        self.home = Path(home).expanduser().resolve()
        self._overrides = dict(overrides or {})
        self.ensure_dirs()

    def set_overrides(self, overrides: dict[str, str]) -> None:
        """Replace the override map. Categories missing from ``overrides`` fall back to defaults."""
        self._overrides = {
            key: str(Path(value).expanduser().resolve())
            for key, value in overrides.items()
            if key in STORAGE_CATEGORIES and key != "database" and value
        }
        self.ensure_dirs()

    def dir(self, category: str) -> Path:
        if category not in STORAGE_CATEGORIES:
            raise KeyError(f"Unknown storage category: {category}")
        override = self._overrides.get(category)
        if override:
            return Path(override)
        if category == "media":
            return self.home / "projects"
        return self.home / category

    def ensure_dirs(self) -> None:
        for category in STORAGE_CATEGORIES:
            self.dir(category).mkdir(parents=True, exist_ok=True)

    @property
    def db_path(self) -> Path:
        return self.dir("database") / "velora.db"

    def overrides(self) -> dict[str, str]:
        return dict(self._overrides)

    def to_dict(self) -> dict[str, str]:
        return {category: str(self.dir(category)) for category in STORAGE_CATEGORIES}
