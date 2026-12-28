"""Background job manager for generation, dubbing and training work.

Jobs run on a bounded thread pool so the API event loop and the desktop UI never
block. Progress updates are persisted to SQLite and broadcast to listeners.
"""
from __future__ import annotations

import logging
import threading
import time
import traceback
from concurrent.futures import ThreadPoolExecutor
from typing import Any, Callable

from ..config import AppSettings
from ..errors import JobCancelledError, NotFoundError, VeloraError
from ..storage.db import Database, new_id, utcnow

log = logging.getLogger("velora.jobs")

TERMINAL_STATES = {"completed", "failed", "cancelled"}


class JobContext:
    """Passed to job runners for progress reporting and cooperative cancellation."""

    def __init__(self, manager: "JobManager", job_id: str, cancel_event: threading.Event):
        self.manager = manager
        self.job_id = job_id
        self._cancel = cancel_event

    @property
    def cancelled(self) -> bool:
        return self._cancel.is_set()

    def check_cancel(self) -> None:
        if self._cancel.is_set():
            raise JobCancelledError("Job was cancelled.")

    def progress(self, percent: float, message: str = "") -> None:
        self.manager._update_progress(self.job_id, percent, message)


class JobManager:
    def __init__(self, db: Database, settings: AppSettings):
        self.db = db
        self.max_queue = max(1, int(settings.max_queue_size))
        self._executor = ThreadPoolExecutor(max_workers=1, thread_name_prefix="velora-job")
        self._cancel_events: dict[str, threading.Event] = {}
        self._listeners: list[Callable[[str, dict[str, Any]], None]] = []
        self._lock = threading.RLock()
        # Jobs left running from a previous process cannot continue; mark them failed.
        for row in self.db.query("SELECT id FROM generation_jobs WHERE status IN ('queued','running','cancelling')"):
            self.db.update(
                "generation_jobs",
                row["id"],
                {"status": "failed", "error": {"code": "interrupted", "message": "Server restarted before the job finished."}, "finished_at": utcnow()},
            )

    def add_listener(self, fn: Callable[[str, dict[str, Any]], None]) -> None:
        self._listeners.append(fn)

    def _emit(self, job: dict[str, Any]) -> None:
        for fn in list(self._listeners):
            try:
                fn("job.updated", job)
            except Exception:  # noqa: BLE001
                log.exception("Job listener failed")

    def active_count(self) -> int:
        return len(self._cancel_events)

    def create(self, kind: str, params: dict[str, Any], runner: Callable[[JobContext], dict[str, Any]]) -> dict[str, Any]:
        job_id = new_id("job")
        row = {
            "id": job_id,
            "kind": kind,
            "status": "queued",
            "progress": 0.0,
            "message": "Queued",
            "params": params,
            "result": {},
            "error": None,
            "created_at": utcnow(),
            "started_at": None,
            "finished_at": None,
        }
        self.db.insert("generation_jobs", row)
        cancel = threading.Event()
        with self._lock:
            self._cancel_events[job_id] = cancel
        job = self.get(job_id)
        self._emit(job)
        self._executor.submit(self._run, job_id, runner, cancel)
        return job

    def _run(self, job_id: str, runner: Callable[[JobContext], dict[str, Any]], cancel: threading.Event) -> None:
        ctx = JobContext(self, job_id, cancel)
        self.db.update("generation_jobs", job_id, {"status": "running", "started_at": utcnow(), "message": "Running"})
        self._emit(self.get(job_id))
        started = time.perf_counter()
        try:
            ctx.check_cancel()
            result = runner(ctx) or {}
            if cancel.is_set():
                raise JobCancelledError("Job was cancelled.")
            self.db.update(
                "generation_jobs",
                job_id,
                {
                    "status": "completed",
                    "progress": 100.0,
                    "message": "Completed",
                    "result": result,
                    "finished_at": utcnow(),
                },
            )
            job = self.get(job_id)
            job["elapsed_seconds"] = round(time.perf_counter() - started, 2)
            self._emit(job)
        except JobCancelledError:
            self.db.update(
                "generation_jobs",
                job_id,
                {"status": "cancelled", "message": "Cancelled", "finished_at": utcnow()},
            )
            self._emit(self.get(job_id))
        except VeloraError as exc:
            log.warning("Job %s failed: %s", job_id, exc.message)
            self.db.update(
                "generation_jobs",
                job_id,
                {"status": "failed", "error": exc.to_dict()["error"], "message": exc.message, "finished_at": utcnow()},
            )
            self._emit(self.get(job_id))
        except Exception as exc:  # noqa: BLE001
            log.error("Job %s crashed: %s\n%s", job_id, exc, traceback.format_exc())
            self.db.update(
                "generation_jobs",
                job_id,
                {
                    "status": "failed",
                    "error": {"code": "internal_error", "message": str(exc)},
                    "message": str(exc),
                    "finished_at": utcnow(),
                },
            )
            self._emit(self.get(job_id))
        finally:
            with self._lock:
                self._cancel_events.pop(job_id, None)

    def _update_progress(self, job_id: str, percent: float, message: str = "") -> None:
        data: dict[str, Any] = {"progress": max(0.0, min(100.0, float(percent)))}
        if message:
            data["message"] = message
        self.db.update("generation_jobs", job_id, data)
        self._emit(self.get(job_id))

    def get(self, job_id: str) -> dict[str, Any]:
        row = self.db.query_one("SELECT * FROM generation_jobs WHERE id = ?", (job_id,))
        if not row:
            raise NotFoundError(f"Job not found: {job_id}")
        return self._normalize(row)

    def list(self, kind: str | None = None, status: str | None = None, limit: int = 50) -> list[dict[str, Any]]:
        sql = "SELECT * FROM generation_jobs WHERE 1=1"
        params: list[Any] = []
        if kind:
            sql += " AND kind = ?"
            params.append(kind)
        if status:
            sql += " AND status = ?"
            params.append(status)
        sql += " ORDER BY created_at DESC LIMIT ?"
        params.append(limit)
        return [self._normalize(r) for r in self.db.query(sql, tuple(params))]

    def cancel(self, job_id: str) -> dict[str, Any]:
        job = self.get(job_id)
        if job["status"] in TERMINAL_STATES:
            return job
        event = self._cancel_events.get(job_id)
        if event:
            event.set()
        if job["status"] == "queued":
            self.db.update("generation_jobs", job_id, {"status": "cancelled", "message": "Cancelled", "finished_at": utcnow()})
        else:
            self.db.update("generation_jobs", job_id, {"status": "cancelling", "message": "Cancelling…"})
        return self.get(job_id)

    def wait(self, job_id: str, timeout: float = 600.0, poll: float = 0.15) -> dict[str, Any]:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            job = self.get(job_id)
            if job["status"] in TERMINAL_STATES:
                return job
            time.sleep(poll)
        return self.get(job_id)

    def shutdown(self) -> None:
        for event in list(self._cancel_events.values()):
            event.set()
        self._executor.shutdown(wait=False, cancel_futures=True)

    @staticmethod
    def _normalize(row: dict[str, Any]) -> dict[str, Any]:
        import json

        def _loads(value: Any, default: Any) -> Any:
            if isinstance(value, (dict, list)):
                return value
            if value in (None, ""):
                return default
            try:
                return json.loads(value)
            except (TypeError, ValueError):
                return default

        row["params"] = _loads(row.get("params"), {})
        row["result"] = _loads(row.get("result"), {})
        err = row.get("error")
        if isinstance(err, str) and err:
            try:
                row["error"] = json.loads(err)
            except ValueError:
                row["error"] = {"code": "error", "message": err}
        return row
