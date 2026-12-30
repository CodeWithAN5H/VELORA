"""Application container wiring all VELORA services together."""
from __future__ import annotations

import logging
import sys
from pathlib import Path
from typing import Any

from .audio_workshop import AudioWorkshop
from .config import AppSettings, StorageManager
from .dubbing import DubbingService
from .generation import GenerationService, JobManager
from .model_manager import ModelManager
from .projects import ProjectManager
from .security import ApiKeyManager
from .storage.backup import BackupManager
from .storage.db import Database, utcnow
from .training import TrainingManager
from .voice_manager import VoiceManager

log = logging.getLogger("velora")

DEFAULT_PREFS: dict[str, Any] = {
    "appearance": {
        "reduced_motion": False,
        "sidebar_collapsed": False,
        "waveform_bars": 140,
    },
    "generation": {
        "auto_master": True,
        "trim_silence": True,
        "default_emotion": "calm",
        "default_pace": 1.0,
    },
    "privacy": {
        "telemetry": False,
        "keep_history": True,
        "redact_text_in_logs": True,
    },
    "updates": {
        "check_on_start": False,
        "channel": "stable",
    },
    "gpu": {
        "device": "auto",
        "unload_after_idle_seconds": 0,
        "max_queue_size": 4,
    },
}


def configure_logging(log_dir: Path, level: str = "INFO") -> None:
    log_dir.mkdir(parents=True, exist_ok=True)
    root = logging.getLogger("velora")
    if getattr(root, "_velora_configured", False):
        return
    root.setLevel(getattr(logging, level.upper(), logging.INFO))
    fmt = logging.Formatter("%(asctime)s %(levelname)s %(name)s: %(message)s")
    file_handler = logging.FileHandler(log_dir / "velora-api.log", encoding="utf-8")
    file_handler.setFormatter(fmt)
    stream_handler = logging.StreamHandler(sys.stderr)
    stream_handler.setFormatter(fmt)
    root.addHandler(file_handler)
    root.addHandler(stream_handler)
    root._velora_configured = True  # type: ignore[attr-defined]


class VeloraApp:
    """Single process-wide container. ``create_app()`` in velora_api builds one of these."""

    def __init__(self, settings: AppSettings | None = None):
        self.settings = settings or AppSettings()
        self.home = self.settings.home_path
        self.home.mkdir(parents=True, exist_ok=True)
        self.db = Database(self.home / "database" / "velora.db")
        overrides = self.db.get_setting("storage.overrides", {}) or {}
        self.storage = StorageManager(self.home, overrides=overrides)
        configure_logging(self.storage.dir("logs"), self.settings.log_level)
        self.keys = ApiKeyManager(self.db)
        self.jobs = JobManager(self.db, self.settings)
        self.models = ModelManager(self.db, self.storage)
        self.voices = VoiceManager(self.db, self.storage)
        self.generation = GenerationService(self.db, self.storage, self.models, self.voices, self.jobs)
        self.projects = ProjectManager(self.db, self.storage, self.generation, self.jobs)
        self.dubbing = DubbingService(self.db, self.storage, self.generation, self.jobs)
        self.workshop = AudioWorkshop(self.db, self.storage, self.generation)
        self.training = TrainingManager(self.db, self.storage, self.models)
        self.backups = BackupManager(
            self.db,
            self.storage.dir("backups"),
            self.home,
            category_dirs={
                "generated": self.storage.dir("generated"),
                "voices": self.storage.dir("voices"),
            },
        )
        self.started_at = utcnow()
        self.ensure_defaults()

    def ensure_defaults(self) -> None:
        for key, value in DEFAULT_PREFS.items():
            if self.db.get_setting(f"pref.{key}") is None:
                self.db.set_setting(f"pref.{key}", value)
        if self.db.get_setting("storage.overrides") is None:
            self.db.set_setting("storage.overrides", self.storage.overrides())

    # --- settings ----------------------------------------------------------
    def prefs(self) -> dict[str, Any]:
        data = {}
        for key, default in DEFAULT_PREFS.items():
            stored = self.db.get_setting(f"pref.{key}", default)
            merged = {**default, **stored} if isinstance(default, dict) and isinstance(stored, dict) else stored
            data[key] = merged
        return data

    def update_prefs(self, patch: dict[str, Any]) -> dict[str, Any]:
        for section, values in patch.items():
            if section not in DEFAULT_PREFS:
                continue
            current = self.db.get_setting(f"pref.{section}", DEFAULT_PREFS[section])
            if isinstance(current, dict) and isinstance(values, dict):
                merged = {**current, **values}
                self.db.set_setting(f"pref.{section}", merged)
                if section == "gpu" and "max_queue_size" in values:
                    self.jobs.max_queue = max(1, int(values["max_queue_size"]))
        return self.prefs()

    def update_storage(self, overrides: dict[str, str]) -> dict[str, str]:
        current = self.storage.overrides()
        for category, path in overrides.items():
            if category in ("database",):
                raise ValueError("The database directory cannot be moved while the server is running.")
            if path is None or str(path).strip() == "":
                current.pop(category, None)
            else:
                current[category] = str(Path(path).expanduser().resolve())
        self.storage.set_overrides(current)
        self.db.set_setting("storage.overrides", self.storage.overrides())
        return self.storage.to_dict()

    def shutdown(self) -> None:
        try:
            self.models.unload()
        except Exception:  # noqa: BLE001
            pass
        self.jobs.shutdown()
