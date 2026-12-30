"""Model manager: discovery, download, verification, single-model load/unload, GPU telemetry."""
from __future__ import annotations

import logging
import shutil
import subprocess
import threading
import time
from pathlib import Path
from typing import Any, Callable

import httpx

from ..audio.ffmpeg import probe as ffprobe_media  # noqa: F401  (re-exported for convenience)
from ..config import StorageManager
from ..errors import (
    ModelLoadError,
    ModelNotFoundError,
    ModelNotInstalledError,
    VeloraError,
)
from ..model_adapters import CATALOG_BY_ID, MODEL_CATALOG, ModelAdapter, ModelStatus, create_adapter
from ..storage.db import Database, utcnow

log = logging.getLogger("velora.models")


_GPU_CACHE_TTL_S = 4.0
_gpu_cache_ts: float = 0.0
_gpu_cache_value: dict[str, Any] | None = None


def clear_gpu_cache() -> None:
    global _gpu_cache_ts, _gpu_cache_value
    _gpu_cache_ts = 0.0
    _gpu_cache_value = None


def gpu_info(force: bool = False) -> dict[str, Any]:
    """Query NVIDIA GPUs through nvidia-smi with a short TTL cache."""
    global _gpu_cache_ts, _gpu_cache_value
    now = time.monotonic()
    if not force and _gpu_cache_value is not None and (now - _gpu_cache_ts) < _GPU_CACHE_TTL_S:
        return dict(_gpu_cache_value)
    try:
        proc = subprocess.run(
            [
                "nvidia-smi",
                "--query-gpu=name,memory.total,memory.used,memory.free,temperature.gpu,utilization.gpu",
                "--format=csv,noheader,nounits",
            ],
            capture_output=True,
            text=True,
            timeout=8,
        )
        if proc.returncode != 0 or not proc.stdout.strip():
            result: dict[str, Any] = {"available": False}
        else:
            line = proc.stdout.strip().splitlines()[0]
            parts = [p.strip() for p in line.split(",")]
            total = float(parts[1])
            used = float(parts[2])
            result = {
                "available": True,
                "name": parts[0],
                "vram_total_mb": total,
                "vram_used_mb": used,
                "vram_free_mb": float(parts[3]),
                "temperature_c": float(parts[4]),
                "utilization_pct": float(parts[5]),
                "vram_total_gb": round(total / 1024, 2),
                "vram_used_gb": round(used / 1024, 2),
            }
    except Exception:  # noqa: BLE001
        result = {"available": False}
    _gpu_cache_value = result
    _gpu_cache_ts = now
    return dict(result)


def cuda_info() -> dict[str, Any]:
    info: dict[str, Any] = {"torch_installed": False, "cuda_available": False}
    try:
        import torch  # type: ignore

        info["torch_installed"] = True
        info["torch_version"] = torch.__version__
        info["cuda_available"] = bool(torch.cuda.is_available())
        if info["cuda_available"]:
            info["cuda_version"] = getattr(torch.version, "cuda", None)
            info["device_name"] = torch.cuda.get_device_name(0)
            free, total = torch.cuda.mem_get_info(0)
            info["vram_free_gb"] = round(free / 1024**3, 2)
            info["vram_total_gb"] = round(total / 1024**3, 2)
    except Exception:  # noqa: BLE001
        pass
    return info


class ModelManager:
    """Owns the model lifecycle. Only one heavyweight model stays loaded at a time."""

    def __init__(self, db: Database, storage: StorageManager):
        self.db = db
        self.storage = storage
        self._adapter: ModelAdapter | None = None
        self._loaded_id: str | None = None
        self._lock = threading.RLock()
        self._progress: dict[str, dict[str, Any]] = {}
        self._cancel_flags: dict[str, threading.Event] = {}
        self._listeners: list[Callable[[str, dict[str, Any]], None]] = []
        self._env_cache: dict[str, tuple[bool, str]] = {}
        self._size_cache: dict[str, tuple[float, bool, int]] = {}

    def loaded_id(self) -> str | None:
        return self._loaded_id

    def _invalidate_scan_cache(self, model_id: str | None = None) -> None:
        if model_id:
            self._size_cache.pop(model_id, None)
        else:
            self._size_cache.clear()

    # --- events ------------------------------------------------------------
    def add_listener(self, fn: Callable[[str, dict[str, Any]], None]) -> None:
        self._listeners.append(fn)

    def _emit(self, event: str, payload: dict[str, Any]) -> None:
        for fn in list(self._listeners):
            try:
                fn(event, payload)
            except Exception:  # noqa: BLE001
                log.exception("Model event listener failed")

    # --- paths -------------------------------------------------------------
    def model_dir(self, model_id: str) -> Path:
        spec = self._spec(model_id)
        return self.storage.dir("models") / spec.id

    def _spec(self, model_id: str):
        spec = CATALOG_BY_ID.get(model_id)
        if not spec:
            raise ModelNotFoundError(
                f"Unknown model id: {model_id}",
                details={"known_models": list(CATALOG_BY_ID)},
            )
        return spec

    def _ensure_row(self, model_id: str) -> dict[str, Any]:
        spec = self._spec(model_id)
        row = self.db.query_one("SELECT * FROM models WHERE id = ?", (model_id,))
        if row is None:
            row = self.db.insert(
                "models",
                {
                    "id": spec.id,
                    "name": spec.name,
                    "engine": spec.engine,
                    "family": spec.family,
                    "status": ModelStatus.NOT_INSTALLED.value,
                    "path": str(self.model_dir(model_id)),
                    "size_bytes": 0,
                    "license": spec.license,
                    "source_url": spec.source_url,
                    "installed_at": None,
                    "last_loaded_at": None,
                    "meta": {},
                },
            )
        return self.db.query_one("SELECT * FROM models WHERE id = ?", (model_id,)) or row

    def is_installed(self, model_id: str) -> bool:
        spec = self._spec(model_id)
        folder = self.model_dir(model_id)
        if not folder.exists():
            return False
        if spec.engine == "piper":
            wanted = {Path(f).name for f in spec.hf_files}
            present = {p.name for p in folder.rglob("*") if p.is_file()}
            return wanted.issubset(present)
        return any(p.is_file() for p in folder.rglob("*"))

    def _dir_size(self, folder: Path) -> int:
        if not folder.exists():
            return 0
        return sum(f.stat().st_size for f in folder.rglob("*") if f.is_file())

    # --- public API --------------------------------------------------------
    def list_models(self) -> list[dict[str, Any]]:
        result = []
        now = time.monotonic()
        for spec in MODEL_CATALOG:
            row = self._ensure_row(spec.id)
            cached_scan = self._size_cache.get(spec.id)
            if cached_scan and (now - cached_scan[0]) < 15.0:
                installed, installed_size = cached_scan[1], cached_scan[2]
            else:
                installed = self.is_installed(spec.id)
                installed_size = self._dir_size(self.model_dir(spec.id)) if installed else 0
                self._size_cache[spec.id] = (now, installed, installed_size)
            cached_env = self._env_cache.get(spec.id)
            if cached_env is not None:
                env_ready, env_reason = cached_env
            else:
                adapter_probe = create_adapter(spec, self.model_dir(spec.id))
                env_ready, env_reason = adapter_probe.check_environment()
                self._env_cache[spec.id] = (env_ready, env_reason)
            if self._loaded_id == spec.id:
                status = ModelStatus.LOADED
            elif self._progress.get(spec.id, {}).get("state") == "downloading":
                status = ModelStatus.DOWNLOADING
            elif row.get("status") == ModelStatus.ERROR.value:
                status = ModelStatus.ERROR
            elif not env_ready and not installed:
                status = ModelStatus.UNAVAILABLE
            elif installed:
                status = ModelStatus.INSTALLED
            else:
                status = ModelStatus.NOT_INSTALLED
            item = spec.to_dict()
            item.update(
                {
                    "status": status.value if isinstance(status, ModelStatus) else status,
                    "installed": installed,
                    "path": str(self.model_dir(spec.id)),
                    "installed_size_bytes": installed_size,
                    "environment_ready": env_ready,
                    "environment_reason": env_reason,
                    "download": self._progress.get(spec.id),
                    "last_error": row.get("meta") if row.get("status") == ModelStatus.ERROR.value else None,
                }
            )
            result.append(item)
        return result

    def get_model(self, model_id: str) -> dict[str, Any]:
        for item in self.list_models():
            if item["id"] == model_id:
                return item
        raise ModelNotFoundError(f"Unknown model id: {model_id}")

    def status(self) -> dict[str, Any]:
        loaded = None
        if self._adapter and self._loaded_id:
            loaded = self._adapter.describe()
            loaded["id"] = self._loaded_id
            loaded["name"] = self._spec(self._loaded_id).name
        return {
            "loaded_model": loaded,
            "loaded_model_id": self._loaded_id,
            "gpu": gpu_info(),
            "cuda": cuda_info(),
            "models_dir": str(self.storage.dir("models")),
        }

    def estimate_remote_size(self, model_id: str) -> int:
        spec = self._spec(model_id)
        if not spec.hf_repo:
            return spec.size_bytes
        try:
            with httpx.Client(timeout=15) as client:
                resp = client.get(f"https://huggingface.co/api/models/{spec.hf_repo}/tree/main", params={"recursive": "true"})
                resp.raise_for_status()
                entries = resp.json()
                if spec.hf_files:
                    wanted = {f.strip("/") for f in spec.hf_files}
                    total = sum(int(e.get("size") or 0) for e in entries if e.get("path") in wanted)
                    if total:
                        return total
                total = sum(int(e.get("size") or 0) for e in entries if e.get("type") == "file")
                return total or spec.size_bytes
        except Exception:  # noqa: BLE001
            return spec.size_bytes

    def start_download(self, model_id: str) -> dict[str, Any]:
        """Start an asynchronous download. Progress is visible through list_models()."""
        spec = self._spec(model_id)
        with self._lock:
            current = self._progress.get(model_id)
            if current and current.get("state") == "downloading":
                return current
            if self.is_installed(model_id):
                return {"state": "already_installed", "model_id": model_id}
            expected = self.estimate_remote_size(model_id)
            cancel = threading.Event()
            self._cancel_flags[model_id] = cancel
            state = {
                "model_id": model_id,
                "state": "downloading",
                "downloaded_bytes": 0,
                "total_bytes": expected,
                "percent": 0.0,
                "message": "Starting download…",
            }
            self._progress[model_id] = state
            self._ensure_row(model_id)
            self.db.update("models", model_id, {"status": ModelStatus.DOWNLOADING.value})

        thread = threading.Thread(target=self._download_worker, args=(spec, expected, cancel), daemon=True)
        thread.start()
        self._emit("model.download.started", state)
        return state

    def cancel_download(self, model_id: str) -> bool:
        flag = self._cancel_flags.get(model_id)
        if flag:
            flag.set()
            return True
        return False

    def _download_worker(self, spec, expected: int, cancel: threading.Event) -> None:
        target = self.model_dir(spec.id)
        tmp_target = target.parent / f".downloading-{spec.id}"
        state = self._progress[spec.id]
        try:
            if tmp_target.exists():
                shutil.rmtree(tmp_target, ignore_errors=True)
            tmp_target.mkdir(parents=True, exist_ok=True)
            stop_poll = threading.Event()

            def poll() -> None:
                last_size = -1
                last_msg = ""
                last_ts = time.monotonic()
                while not stop_poll.is_set():
                    now = time.monotonic()
                    size = self._dir_size(tmp_target)
                    dt = max(now - last_ts, 1e-3)
                    if last_size >= 0 and size >= last_size:
                        speed = (size - last_size) / dt
                        state["speed_bps"] = round(speed, 1)
                    state["downloaded_bytes"] = size
                    if expected > 0:
                        state["percent"] = round(min(99.0, size / expected * 100), 1)
                    msg = str(state.get("message") or "")
                    if size != last_size or msg != last_msg:
                        self._emit("model.download.progress", dict(state))
                        last_size = size
                        last_msg = msg
                        last_ts = now
                    stop_poll.wait(0.5)

            poller = threading.Thread(target=poll, daemon=True)
            poller.start()
            try:
                self._do_download(spec, tmp_target, cancel, state)
            finally:
                stop_poll.set()
                poller.join(timeout=2)
            if cancel.is_set():
                shutil.rmtree(tmp_target, ignore_errors=True)
                state.update({"state": "cancelled", "message": "Download cancelled"})
                self._set_status(spec.id, ModelStatus.NOT_INSTALLED)
                self._emit("model.download.cancelled", state)
                return
            if target.exists():
                shutil.rmtree(target, ignore_errors=True)
            tmp_target.rename(target)
            size = self._dir_size(target)
            self._set_status(spec.id, ModelStatus.INSTALLED, installed_at=utcnow(), size_bytes=size)
            state.update(
                {
                    "state": "completed",
                    "downloaded_bytes": size,
                    "total_bytes": size,
                    "percent": 100.0,
                    "message": "Installed",
                }
            )
            self._emit("model.download.completed", state)
        except Exception as exc:  # noqa: BLE001
            log.warning("Model download failed for %s: %s", spec.id, exc)
            shutil.rmtree(tmp_target, ignore_errors=True)
            state.update({"state": "error", "message": str(exc)})
            self._set_status(spec.id, ModelStatus.ERROR, meta={"stage": "download", "error": str(exc)})
            self._emit("model.download.error", state)

    def _do_download(self, spec, dest: Path, cancel: threading.Event, state: dict[str, Any]) -> None:
        from huggingface_hub import HfApi, hf_hub_download, snapshot_download  # type: ignore

        if spec.hf_files:
            for remote in spec.hf_files:
                if cancel.is_set():
                    return
                state["message"] = f"Downloading {Path(remote).name}…"
                path = hf_hub_download(
                    repo_id=spec.hf_repo, filename=remote, local_dir=str(dest), local_dir_use_symlinks=False
                )
                # Flatten nested repo paths (e.g. en/en_US/lessac/medium/x.onnx) into the model folder.
                flat = dest / Path(remote).name
                src = Path(path)
                if src.resolve() != flat.resolve():
                    shutil.copyfile(src, flat)
                log.info("Downloaded %s -> %s", remote, flat)
            for child in list(dest.iterdir()):
                if child.is_dir() and child.name not in (".cache",):
                    shutil.rmtree(child, ignore_errors=True)
            cache_dir = dest / ".cache"
            if cache_dir.exists():
                shutil.rmtree(cache_dir, ignore_errors=True)
        else:
            # Download file-by-file so cancel.is_set() can abort between files
            # instead of waiting for the entire multi-GB snapshot_download().
            try:
                files = HfApi().list_repo_files(repo_id=spec.hf_repo)
            except Exception:  # noqa: BLE001
                files = []
            if files:
                for idx, remote in enumerate(files):
                    if cancel.is_set():
                        log.info("Download cancelled for %s before %s", spec.id, remote)
                        return
                    state["message"] = f"Downloading {Path(remote).name} ({idx + 1}/{len(files)})…"
                    hf_hub_download(repo_id=spec.hf_repo, filename=remote, local_dir=str(dest))
            else:
                state["message"] = "Downloading model files from Hugging Face…"
                snapshot_download(repo_id=spec.hf_repo, local_dir=str(dest), max_workers=4)
        self._invalidate_scan_cache(spec.id)

    def _set_status(self, model_id: str, status: ModelStatus, **fields: Any) -> None:
        data: dict[str, Any] = {"status": status.value}
        data.update(fields)
        self.db.update("models", model_id, data)

    def delete_model(self, model_id: str) -> None:
        self._spec(model_id)
        if self._loaded_id == model_id:
            self.unload()
        flag = self._cancel_flags.get(model_id)
        if flag:
            flag.set()
        folder = self.model_dir(model_id)
        if folder.exists():
            shutil.rmtree(folder, ignore_errors=True)
        self._set_status(model_id, ModelStatus.NOT_INSTALLED, size_bytes=0, installed_at=None)
        self._progress.pop(model_id, None)
        self._invalidate_scan_cache(model_id)

    def load(self, model_id: str, device: str = "auto") -> dict[str, Any]:
        spec = self._spec(model_id)
        if self._loaded_id == model_id and self._adapter and self._adapter.loaded:
            return self._adapter.describe()
        if not self.is_installed(model_id):
            raise ModelNotInstalledError(
                f"Model '{spec.name}' is not installed.",
                hint="Download it first through POST /v1/models/download or the Models settings.",
            )
        with self._lock:
            if self._loaded_id and self._loaded_id != model_id:
                log.info("Unloading %s before loading %s", self._loaded_id, model_id)
                self.unload()
            adapter = create_adapter(spec, self.model_dir(model_id), device=device)
            ready, reason = adapter.check_environment()
            if not ready:
                self._set_status(model_id, ModelStatus.UNAVAILABLE, meta={"error": reason})
                raise VeloraError(
                    f"Model environment is not ready: {reason}",
                    hint="Install the required Python packages for this engine.",
                )
            started = time.perf_counter()
            self._set_status(model_id, ModelStatus.LOADING)
            try:
                adapter.load()
            except VeloraError as exc:
                self._set_status(model_id, ModelStatus.ERROR, meta={"stage": "load", "error": exc.message})
                self._emit("model.load.error", {"model_id": model_id, "error": exc.to_dict()})
                raise
            except Exception as exc:  # noqa: BLE001
                self._set_status(model_id, ModelStatus.ERROR, meta={"stage": "load", "error": str(exc)})
                raise ModelLoadError(f"Failed to load {spec.name}: {exc}") from exc
            elapsed = round(time.perf_counter() - started, 2)
            self._adapter = adapter
            self._loaded_id = model_id
            self._set_status(model_id, ModelStatus.LOADED, last_loaded_at=utcnow())
            payload = adapter.describe()
            payload["load_seconds"] = elapsed
            payload["id"] = model_id
            self._emit("model.loaded", payload)
            return payload

    def unload(self) -> dict[str, Any]:
        with self._lock:
            if not self._adapter or not self._loaded_id:
                return {"unloaded": None}
            model_id = self._loaded_id
            try:
                self._adapter.unload()
            finally:
                self._adapter = None
                self._loaded_id = None
            if self.is_installed(model_id):
                self._set_status(model_id, ModelStatus.INSTALLED)
            self._emit("model.unloaded", {"model_id": model_id})
            return {"unloaded": model_id}

    def ensure_loaded(self, model_id: str | None = None, device: str = "auto") -> ModelAdapter:
        """Return a loaded adapter, loading the preferred model when needed."""
        if self._adapter and self._adapter.loaded and (model_id is None or model_id == self._loaded_id):
            return self._adapter
        target = model_id
        if target is None:
            if self._loaded_id:
                target = self._loaded_id
            else:
                installed = [m for m in self.list_models() if m["installed"] and m["environment_ready"]]
                defaults = [m for m in installed if m["default"]]
                pick = (defaults or installed or [None])[0]
                if pick is None:
                    raise ModelNotInstalledError(
                        "No usable local model is installed.",
                        hint="Download a model in Voice/Model settings, for example Piper English (Lessac).",
                    )
                target = pick["id"]
        self.load(target, device=device)
        assert self._adapter is not None
        return self._adapter

    @property
    def loaded_model_id(self) -> str | None:
        return self._loaded_id
