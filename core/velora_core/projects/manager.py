"""Dialogue Studio: projects, scenes, characters, lines, line and batch generation, scene export."""
from __future__ import annotations

import logging
import shutil
from typing import Any

import numpy as np

from ..audio import processor, wav
from ..config import StorageManager
from ..errors import NotFoundError, ValidationError
from ..generation.service import GenerationService, SpeechRequest
from ..generation.jobs import JobContext, JobManager
from ..storage.db import Database, new_id, utcnow

log = logging.getLogger("velora.projects")

SPEAKER_COLORS = ["#7B6CF6", "#38BDF8", "#34D399", "#F5B041", "#E879A6"]
CHARACTER_COLORS = SPEAKER_COLORS


class ProjectManager:
    def __init__(self, db: Database, storage: StorageManager, generation: GenerationService, jobs: JobManager):
        self.db = db
        self.storage = storage
        self.generation = generation
        self.jobs = jobs

    # --- projects ----------------------------------------------------------
    def create_project(self, name: str, kind: str = "dialogue", description: str = "") -> dict[str, Any]:
        if not name.strip():
            raise ValidationError("Project name is required.")
        now = utcnow()
        pid = new_id("proj")
        self.db.insert(
            "projects",
            {
                "id": pid,
                "name": name.strip(),
                "kind": kind,
                "description": description,
                "meta": {},
                "created_at": now,
                "updated_at": now,
            },
        )
        if kind == "dialogue":
            self.create_scene(pid, "Scene 01")
        return self.get_project(pid)

    def list_projects(self, kind: str | None = None) -> list[dict[str, Any]]:
        if kind:
            rows = self.db.query("SELECT * FROM projects WHERE kind = ? ORDER BY updated_at DESC", (kind,))
        else:
            rows = self.db.query("SELECT * FROM projects ORDER BY updated_at DESC")
        return [self._normalize_project(r) for r in rows]

    def get_project(self, project_id: str) -> dict[str, Any]:
        row = self.db.query_one("SELECT * FROM projects WHERE id = ?", (project_id,))
        if not row:
            raise NotFoundError(f"Project not found: {project_id}")
        project = self._normalize_project(row)
        project["scenes"] = self.list_scenes(project_id)
        project["characters"] = self.list_characters(project_id)
        return project

    def update_project(self, project_id: str, **fields: Any) -> dict[str, Any]:
        self.get_project(project_id)
        data = {k: v for k, v in fields.items() if k in {"name", "description"} and v is not None}
        data["updated_at"] = utcnow()
        self.db.update("projects", project_id, data)
        return self.get_project(project_id)

    def delete_project(self, project_id: str) -> None:
        self.get_project(project_id)
        self.db.delete("projects", project_id)

    @staticmethod
    def _normalize_project(row: dict[str, Any]) -> dict[str, Any]:
        import json

        row = dict(row)
        if isinstance(row.get("meta"), str):
            try:
                row["meta"] = json.loads(row["meta"])
            except ValueError:
                row["meta"] = {}
        return row

    # --- scenes ------------------------------------------------------------
    def create_scene(self, project_id: str, title: str) -> dict[str, Any]:
        self.get_project(project_id)
        existing = self.db.query("SELECT id FROM scenes WHERE project_id = ?", (project_id,))
        sid = new_id("scene")
        self.db.insert(
            "scenes",
            {
                "id": sid,
                "project_id": project_id,
                "title": title.strip() or f"Scene {len(existing) + 1:02d}",
                "position": len(existing),
                "created_at": utcnow(),
            },
        )
        return self.db.query_one("SELECT * FROM scenes WHERE id = ?", (sid,))  # type: ignore[return-value]

    def list_scenes(self, project_id: str) -> list[dict[str, Any]]:
        scenes = self.db.query("SELECT * FROM scenes WHERE project_id = ? ORDER BY position, created_at", (project_id,))
        for scene in scenes:
            lines = self.db.query("SELECT * FROM dialogue_lines WHERE scene_id = ?", (scene["id"],))
            scene["line_count"] = len(lines)
            scene["duration"] = round(sum(float(line.get("duration") or 0) for line in lines), 2)
        return scenes

    def get_scene(self, scene_id: str) -> dict[str, Any]:
        scene = self.db.query_one("SELECT * FROM scenes WHERE id = ?", (scene_id,))
        if not scene:
            raise NotFoundError(f"Scene not found: {scene_id}")
        scene["lines"] = self.list_lines(scene_id)
        return scene

    def delete_scene(self, scene_id: str) -> None:
        self.get_scene(scene_id)
        self.db.delete("scenes", scene_id)

    # --- characters --------------------------------------------------------
    def create_character(
        self, project_id: str, name: str, voice_id: str | None = None, notes: str = "", color: str | None = None
    ) -> dict[str, Any]:
        if not name.strip():
            raise ValidationError("Character name is required.")
        self.get_project(project_id)
        existing = self.db.query("SELECT id FROM characters WHERE project_id = ?", (project_id,))
        cid = new_id("char")
        self.db.insert(
            "characters",
            {
                "id": cid,
                "project_id": project_id,
                "name": name.strip(),
                "voice_id": voice_id,
                "color": color or CHARACTER_COLORS[len(existing) % len(CHARACTER_COLORS)],
                "notes": notes,
                "created_at": utcnow(),
            },
        )
        return self.db.query_one("SELECT * FROM characters WHERE id = ?", (cid,))  # type: ignore[return-value]

    def list_characters(self, project_id: str) -> list[dict[str, Any]]:
        return self.db.query("SELECT * FROM characters WHERE project_id = ? ORDER BY created_at", (project_id,))

    def update_character(self, character_id: str, **fields: Any) -> dict[str, Any]:
        row = self.db.query_one("SELECT * FROM characters WHERE id = ?", (character_id,))
        if not row:
            raise NotFoundError(f"Character not found: {character_id}")
        data = {k: v for k, v in fields.items() if k in {"name", "voice_id", "notes", "color"} and v is not None}
        self.db.update("characters", character_id, data)
        return self.db.query_one("SELECT * FROM characters WHERE id = ?", (character_id,))  # type: ignore[return-value]

    def delete_character(self, character_id: str) -> None:
        row = self.db.query_one("SELECT * FROM characters WHERE id = ?", (character_id,))
        if not row:
            raise NotFoundError(f"Character not found: {character_id}")
        self.db.delete("characters", character_id)

    # --- lines -------------------------------------------------------------
    def add_line(
        self,
        scene_id: str,
        text: str = "",
        character_id: str | None = None,
        voice_id: str | None = None,
        emotion: str = "neutral",
        instruction: str = "",
    ) -> dict[str, Any]:
        self.get_scene(scene_id)
        existing = self.db.query("SELECT id FROM dialogue_lines WHERE scene_id = ?", (scene_id,))
        if character_id and not voice_id:
            char = self.db.query_one("SELECT * FROM characters WHERE id = ?", (character_id,))
            if char:
                voice_id = char.get("voice_id")
        lid = new_id("line")
        self.db.insert(
            "dialogue_lines",
            {
                "id": lid,
                "scene_id": scene_id,
                "position": len(existing),
                "character_id": character_id,
                "voice_id": voice_id,
                "text": text,
                "emotion": emotion or "neutral",
                "instruction": instruction,
                "audio_asset_id": None,
                "duration": 0.0,
                "status": "draft",
                "updated_at": utcnow(),
            },
        )
        return self._line(lid)

    def _line(self, line_id: str) -> dict[str, Any]:
        row = self.db.query_one(
            """
            SELECT l.*, c.name AS character_name, c.color AS character_color, v.name AS voice_name
            FROM dialogue_lines l
            LEFT JOIN characters c ON c.id = l.character_id
            LEFT JOIN voices v ON v.id = COALESCE(l.voice_id, c.voice_id)
            WHERE l.id = ?
            """,
            (line_id,),
        )
        if not row:
            raise NotFoundError(f"Dialogue line not found: {line_id}")
        return row

    def list_lines(self, scene_id: str) -> list[dict[str, Any]]:
        rows = self.db.query(
            """
            SELECT l.*, c.name AS character_name, c.color AS character_color, v.name AS voice_name
            FROM dialogue_lines l
            LEFT JOIN characters c ON c.id = l.character_id
            LEFT JOIN voices v ON v.id = COALESCE(l.voice_id, c.voice_id)
            WHERE l.scene_id = ?
            ORDER BY l.position, l.updated_at
            """,
            (scene_id,),
        )
        return rows

    def update_line(self, line_id: str, **fields: Any) -> dict[str, Any]:
        self._line(line_id)
        allowed = {"text", "character_id", "voice_id", "emotion", "instruction", "audio_asset_id", "duration", "status", "position"}
        data = {k: v for k, v in fields.items() if k in allowed}
        data["updated_at"] = utcnow()
        self.db.update("dialogue_lines", line_id, data)
        return self._line(line_id)

    def delete_line(self, line_id: str) -> None:
        self._line(line_id)
        self.db.delete("dialogue_lines", line_id)

    def _line_request(self, line: dict[str, Any], model_id: str | None, source: str) -> SpeechRequest:
        text = (line.get("text") or "").strip()
        if not text:
            raise ValidationError("Dialogue line has no text.")
        voice_id = line.get("voice_id")
        if not voice_id and line.get("character_id"):
            char = self.db.query_one("SELECT voice_id FROM characters WHERE id = ?", (line["character_id"],))
            voice_id = char.get("voice_id") if char else None
        # Check target model capabilities so non-cloning models (e.g. Piper)
        # fall back to their default voice instead of failing with CapabilityError.
        target_model_id = model_id or self.generation.models.loaded_id()
        supports_cloning = True
        if target_model_id:
            try:
                spec = self.generation.models._spec(target_model_id)
                supports_cloning = bool(spec.capabilities.zero_shot_cloning)
            except Exception:  # noqa: BLE001
                supports_cloning = True
        language = "en"
        use_voice_id: str | None = voice_id if supports_cloning else None
        if voice_id:
            try:
                voice = self.generation.voices.get(voice_id)
                language = voice.get("language") or "en"
            except Exception:  # noqa: BLE001
                if supports_cloning:
                    raise
        elif supports_cloning:
            raise ValidationError(
                f"Character '{line.get('character_name') or 'Unknown'}' has no voice assigned.",
                hint="Assign a voice profile to the character or line first, or select a model with a built-in voice.",
            )
        return SpeechRequest(
            text=text,
            model_id=model_id,
            voice_id=use_voice_id,
            language=language,
            emotion=line.get("emotion") or "neutral",
            instruction=line.get("instruction") or None,
            source=source,
        )

    def generate_line(self, line_id: str, model_id: str | None = None) -> dict[str, Any]:
        """Submit a background job that regenerates one line."""
        line = self._line(line_id)
        req = self._line_request(line, model_id, source="dialogue")

        def runner(ctx: JobContext) -> dict[str, Any]:
            ctx.progress(2, "Generating line")
            self.db.update("dialogue_lines", line_id, {"status": "generating", "updated_at": utcnow()})
            try:
                result = self.generation.synthesize(req, ctx)
            except Exception:
                self.db.update("dialogue_lines", line_id, {"status": "failed", "updated_at": utcnow()})
                raise
            self.db.update(
                "dialogue_lines",
                line_id,
                {
                    "audio_asset_id": result["id"],
                    "duration": result["duration"],
                    "status": "ready",
                    "updated_at": utcnow(),
                },
            )
            return {"line_id": line_id, "asset": result}

        return self.jobs.create("dialogue_line", {"line_id": line_id, "model_id": model_id}, runner)

    def batch_generate(self, scene_id: str, model_id: str | None = None) -> dict[str, Any]:
        scene = self.get_scene(scene_id)
        lines = [line for line in scene["lines"] if (line.get("text") or "").strip()]
        if not lines:
            raise ValidationError("Scene has no dialogue text to generate.")

        def runner(ctx: JobContext) -> dict[str, Any]:
            generated: list[dict[str, Any]] = []
            errors: list[dict[str, Any]] = []
            for idx, line in enumerate(lines):
                if ctx.cancelled:
                    from ..errors import JobCancelledError

                    raise JobCancelledError("Batch cancelled.")
                ctx.progress(100.0 * idx / len(lines), f"Line {idx + 1} of {len(lines)}")
                try:
                    req = self._line_request(line, model_id, source="dialogue")
                    self.db.update("dialogue_lines", line["id"], {"status": "generating", "updated_at": utcnow()})
                    result = self.generation.synthesize(req, ctx)
                    self.db.update(
                        "dialogue_lines",
                        line["id"],
                        {
                            "audio_asset_id": result["id"],
                            "duration": result["duration"],
                            "status": "ready",
                            "updated_at": utcnow(),
                        },
                    )
                    generated.append({"line_id": line["id"], "asset_id": result["id"], "duration": result["duration"]})
                except Exception as exc:  # noqa: BLE001
                    self.db.update("dialogue_lines", line["id"], {"status": "failed", "updated_at": utcnow()})
                    errors.append({"line_id": line["id"], "error": str(exc)})
            return {"generated": generated, "errors": errors, "scene_id": scene_id}

        return self.jobs.create("dialogue_batch", {"scene_id": scene_id, "model_id": model_id}, runner)

    def stitch_scene(self, scene_id: str, gap_ms: float = 350.0, filename: str | None = None) -> dict[str, Any]:
        scene = self.get_scene(scene_id)
        clips: list[np.ndarray] = []
        sr: int | None = None
        missing: list[str] = []
        for line in scene["lines"]:
            asset_id = line.get("audio_asset_id")
            if not asset_id:
                missing.append(line["id"])
                continue
            asset = self.generation.get_asset(asset_id)
            path = self.generation.asset_path(asset)
            if not path.exists():
                missing.append(line["id"])
                continue
            data, rate = wav.load_audio(path)
            if sr is None:
                sr = rate
            elif rate != sr:
                from ..audio import ffmpeg

                tmp = self.storage.dir("cache") / f".stitch-{new_id('s')}.wav"
                try:
                    ffmpeg.convert_audio(path, tmp, sample_rate=sr, channels=1)
                    data, _ = wav.load_audio(tmp)
                finally:
                    tmp.unlink(missing_ok=True)
            clips.append(wav.to_mono(data))
        if not clips:
            raise ValidationError(
                "No generated lines to export yet. Generate the scene first.",
                hint="Use Batch Generate to render all lines that have a voice.",
            )
        assert sr is not None
        stitched = processor.stitch(clips, sr, gap_ms=gap_ms)
        tmp_out = self.storage.dir("cache") / f".scene-{new_id('sc')}.wav"
        wav.save_audio(tmp_out, stitched, sr)
        asset = self.generation._register_asset(
            tmp_out,
            source="dialogue_scene",
            meta={
                "scene_id": scene_id,
                "project_name": self.get_project(scene["project_id"])["name"],
                "scene_title": scene["title"],
                "gap_ms": gap_ms,
                "missing_lines": missing,
                "filename": filename or f"{scene['title'].lower().replace(' ', '_')}.wav",
            },
        )
        return asset
