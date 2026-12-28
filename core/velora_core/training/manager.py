"""Advanced voice fine-tuning: dataset validation/preparation and honest capability gating.

Fine-tuning is distinct from zero-shot cloning. VELORA validates and prepares datasets
and only starts training when the selected model declares fine-tuning support AND the
machine meets the memory requirement reported by the model provider. Training execution
is delegated to the model's official fine-tuning script; on the RTX 3060 12 GB, VoxCPM2
LoRA training (~20 GB VRAM per upstream docs) is honestly reported as unavailable.
"""
from __future__ import annotations

import json
import logging
import shutil
from pathlib import Path
from typing import Any

from ..audio import ffmpeg
from ..config import StorageManager
from ..errors import NotFoundError, TrainingUnavailableError, ValidationError
from ..model_manager import ModelManager, gpu_info
from ..storage.db import Database, new_id, utcnow
from ..storage.paths import ALLOWED_AUDIO_EXT, safe_filename, validate_extension
from ..voice_manager import analyze_audio, validate_reference

log = logging.getLogger("velora.training")

# Approximate VRAM needed by upstream fine-tuning recipes (from official docs).
FINETUNE_VRAM_GB = {"voxcpm2": 20.0}
DEFAULT_FINETUNE_VRAM_GB = 16.0


class TrainingManager:
    def __init__(self, db: Database, storage: StorageManager, models: ModelManager):
        self.db = db
        self.storage = storage
        self.models = models

    def dataset_dir(self, dataset_id: str) -> Path:
        return self.storage.dir("projects") / "training" / dataset_id

    def validate_dataset(self, files: list[tuple[str, bytes]]) -> dict[str, Any]:
        """Validate uploaded clips and store them as a prepared dataset with a JSONL manifest."""
        if not files:
            raise ValidationError("Add at least one audio clip.")
        dataset_id = new_id("ds")
        folder = self.dataset_dir(dataset_id) / "clips"
        folder.mkdir(parents=True, exist_ok=True)
        clips: list[dict[str, Any]] = []
        total = 0.0
        for filename, data in files:
            safe = safe_filename(filename)
            ext = validate_extension(safe, ALLOWED_AUDIO_EXT)
            clip_id = new_id("clip")
            target = folder / f"{clip_id}{ext}"
            target.write_bytes(data)
            try:
                metrics = analyze_audio(target)
            except Exception as exc:  # noqa: BLE001
                target.unlink(missing_ok=True)
                clips.append({"file": safe, "ok": False, "error": str(exc)})
                continue
            status, message, warnings = validate_reference(metrics)
            # Training clips may be short; only quality warnings matter here.
            hard_issues = []
            if metrics["duration"] < 1.0:
                hard_issues.append("Clip is shorter than 1 second.")
            if metrics["clipping_pct"] > 5.0:
                hard_issues.append("Heavy clipping detected.")
            ok = not hard_issues
            if ok:
                total += metrics["duration"]
            clips.append(
                {
                    "file": safe,
                    "clip_path": str(target),
                    "ok": ok,
                    "issues": hard_issues,
                    "warnings": warnings,
                    "duration": metrics["duration"],
                    "snr_db": metrics["snr_db"],
                    "clipping_pct": metrics["clipping_pct"],
                    "quality_status": status,
                    "message": message,
                }
            )
        valid = [c for c in clips if c["ok"]]
        minutes = round(total / 60.0, 2)
        ready = len(valid) >= 3 and minutes >= 1.0
        manifest_path = self.dataset_dir(dataset_id) / "manifest.jsonl"
        with open(manifest_path, "w", encoding="utf-8") as fh:
            for clip in valid:
                fh.write(json.dumps({"audio": clip["clip_path"], "text": ""}) + "\n")
        report = {
            "dataset_id": dataset_id,
            "clips": clips,
            "valid_clips": len(valid),
            "total_clips": len(clips),
            "total_duration_seconds": round(total, 2),
            "total_minutes": minutes,
            "ready": ready,
            "recommendation": (
                "Dataset is ready for fine-tuning preparation."
                if ready
                else "Add more clean speech: aim for at least 5–10 minutes across 3+ clips for a usable adapter."
            ),
            "manifest_path": str(manifest_path),
            "created_at": utcnow(),
        }
        self.db.insert(
            "projects",
            {
                "id": dataset_id,
                "name": f"Training dataset {dataset_id[-6:]}",
                "kind": "training_dataset",
                "description": f"{len(valid)}/{len(clips)} valid clips, {minutes} min",
                "meta": report,
                "created_at": report["created_at"],
                "updated_at": report["created_at"],
            },
        )
        return report

    def get_dataset(self, dataset_id: str) -> dict[str, Any]:
        row = self.db.query_one("SELECT * FROM projects WHERE id = ? AND kind = 'training_dataset'", (dataset_id,))
        if not row:
            raise NotFoundError(f"Training dataset not found: {dataset_id}")
        meta = row["meta"]
        if isinstance(meta, str):
            meta = json.loads(meta)
        return meta

    def requirements(self, model_id: str) -> dict[str, Any]:
        model = self.models.get_model(model_id)
        caps = model["capabilities"]
        needed = FINETUNE_VRAM_GB.get(model_id, DEFAULT_FINETUNE_VRAM_GB)
        gpu = gpu_info()
        available_gb = gpu.get("vram_total_gb", 0.0) if gpu.get("available") else 0.0
        supported = bool(caps.get("supports_fine_tuning"))
        can_run = supported and gpu.get("available", False) and available_gb >= needed
        reasons: list[str] = []
        if not supported:
            reasons.append(f"{model['name']} does not declare fine-tuning support.")
        if not gpu.get("available"):
            reasons.append("No NVIDIA GPU detected.")
        elif available_gb < needed:
            reasons.append(f"GPU has {available_gb} GB VRAM; the upstream recipe needs about {needed} GB.")
        return {
            "model_id": model_id,
            "model_name": model["name"],
            "supported_by_model": supported,
            "required_vram_gb": needed,
            "gpu_vram_gb": available_gb,
            "can_train_on_this_machine": can_run,
            "reasons": reasons,
            "note": "Fine-tuning executes the model provider's official training script. Zero-shot cloning works without training.",
        }

    def start_training(
        self,
        *,
        model_id: str,
        dataset_id: str,
        voice_name: str,
        method: str = "lora",
        epochs: int = 5,
        lora_rank: int = 32,
    ) -> dict[str, Any]:
        req = self.requirements(model_id)
        if not req["supported_by_model"]:
            raise TrainingUnavailableError(
                f"{req['model_name']} does not support fine-tuning.",
                hint="Use zero-shot cloning, or choose a model that declares fine-tuning.",
            )
        if not req["can_train_on_this_machine"]:
            raise TrainingUnavailableError(
                "This machine cannot run fine-tuning for the selected model.",
                hint=" ".join(req["reasons"]) + " Use zero-shot cloning instead.",
                details=req,
            )
        dataset = self.get_dataset(dataset_id)
        if not dataset.get("ready"):
            raise TrainingUnavailableError(
                "The training dataset is not ready.",
                hint=dataset.get("recommendation", "Add more clean speech clips."),
            )
        raise TrainingUnavailableError(
            "Fine-tuning execution is not enabled in this build.",
            hint=(
                "The validated dataset and JSONL manifest are ready at the dataset path. "
                "Run the official training script for the selected model, then register the adapter as a trained voice profile."
            ),
            details={"dataset_id": dataset_id, "manifest_path": dataset.get("manifest_path"), "voice_name": voice_name, "method": method},
        )

    def list_datasets(self) -> list[dict[str, Any]]:
        rows = self.db.query("SELECT * FROM projects WHERE kind = 'training_dataset' ORDER BY updated_at DESC")
        out = []
        for row in rows:
            meta = row["meta"]
            if isinstance(meta, str):
                try:
                    meta = json.loads(meta)
                except ValueError:
                    meta = {}
            meta.pop("clips", None)
            out.append(meta)
        return out
