"""Backup and restore for the VELORA SQLite database and optional assets."""
from __future__ import annotations

import json
import shutil
import sqlite3
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from ..errors import NotFoundError, ValidationError
from .db import Database

BACKUP_MANIFEST = "manifest.json"


class BackupManager:
    def __init__(self, db: Database, backup_dir: Path, home: Path, category_dirs: dict[str, Path] | None = None):
        self.db = db
        self.backup_dir = Path(backup_dir)
        self.home = Path(home)
        self.category_dirs = {k: Path(v) for k, v in (category_dirs or {}).items()}
        self.backup_dir.mkdir(parents=True, exist_ok=True)

    def create(self, label: str = "manual", include_generated: bool = False) -> dict[str, Any]:
        stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
        safe_label = "".join(c for c in label if c.isalnum() or c in "-_") or "manual"
        target = self.backup_dir / f"velora-backup-{stamp}-{safe_label}.zip"
        counter = 1
        while target.exists():
            target = self.backup_dir / f"velora-backup-{stamp}-{safe_label}-{counter}.zip"
            counter += 1
        tmp_db = self.backup_dir / f".tmp-{stamp}.db"
        try:
            src = sqlite3.connect(str(self.db.path))
            dst = sqlite3.connect(str(tmp_db))
            try:
                src.backup(dst)
            finally:
                dst.close()
                src.close()
            manifest = {
                "product": "VELORA",
                "format": 1,
                "created_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
                "label": label,
                "includes_generated": bool(include_generated),
            }
            with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as zf:
                zf.write(tmp_db, "database/velora.db")
                zf.writestr(BACKUP_MANIFEST, json.dumps(manifest, indent=2))
                if include_generated:
                    for category in ("generated", "voices"):
                        folder = self.category_dirs.get(category) or (self.home / category)
                        if folder.exists():
                            for f in folder.rglob("*"):
                                if f.is_file():
                                    zf.write(f, f"files/{category}/{f.relative_to(folder).as_posix()}")
        finally:
            if tmp_db.exists():
                tmp_db.unlink()
        return {"filename": target.name, "path": str(target), "size_bytes": target.stat().st_size}

    def list(self) -> list[dict[str, Any]]:
        items = []
        for f in sorted(self.backup_dir.glob("velora-backup-*.zip"), reverse=True):
            stat = f.stat()
            items.append(
                {
                    "filename": f.name,
                    "size_bytes": stat.st_size,
                    "modified": stat.st_mtime,
                    "created_at": datetime.fromtimestamp(stat.st_mtime, timezone.utc).isoformat(timespec="seconds"),
                }
            )
        return items

    def restore(self, filename: str) -> dict[str, Any]:
        safe = Path(filename).name
        source = self.backup_dir / safe
        if not source.exists():
            raise NotFoundError(f"Backup not found: {safe}")
        with zipfile.ZipFile(source) as zf:
            names = set(zf.namelist())
            if "database/velora.db" not in names:
                raise ValidationError("Backup archive does not contain a VELORA database.")
            manifest = json.loads(zf.read(BACKUP_MANIFEST)) if BACKUP_MANIFEST in names else {}
            safety = self.create(label="pre-restore")
            tmp_dir = self.backup_dir / ".restore-tmp"
            if tmp_dir.exists():
                shutil.rmtree(tmp_dir)
            tmp_dir.mkdir(parents=True)
            zf.extract("database/velora.db", tmp_dir)
            restored = tmp_dir / "database" / "velora.db"
            # Validate the backup database before swapping it in.
            test_conn = sqlite3.connect(str(restored))
            try:
                test_conn.execute("SELECT count(*) FROM settings").fetchone()
            except sqlite3.DatabaseError as exc:
                raise ValidationError(f"Backup database is corrupt: {exc}") from exc
            finally:
                test_conn.close()
            for member in zf.namelist():
                if member.startswith("files/") and not member.endswith("/"):
                    rel = Path(member).relative_to("files")
                    if ".." in rel.parts:
                        continue
                    dest = (self.home / rel).resolve()
                    if not str(dest).startswith(str(self.home.resolve())):
                        continue
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    with zf.open(member) as src_f, open(dest, "wb") as dst_f:
                        shutil.copyfileobj(src_f, dst_f)
            dst_conn = sqlite3.connect(str(self.db.path))
            src_conn = sqlite3.connect(str(restored))
            try:
                src_conn.backup(dst_conn)
            finally:
                src_conn.close()
                dst_conn.close()
            shutil.rmtree(tmp_dir, ignore_errors=True)
        self.db.migrate()
        return {"restored": safe, "safety_backup": safety["filename"], "manifest": manifest}
