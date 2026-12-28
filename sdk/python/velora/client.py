"""VELORA Python SDK — a thin, typed client over the local REST API.

Example::

    from velora import VeloraClient

    client = VeloraClient("http://127.0.0.1:8765")
    voices = client.voices.list()
    job = client.speech.generate(text="Welcome to VELORA.", voice_id="voice_...", language="en")
    result = client.jobs.wait(job["id"])
    client.assets.download(result["result"]["id"], "output.wav")
"""
from __future__ import annotations

import os
import time
from pathlib import Path
from typing import Any, BinaryIO

import httpx

__all__ = ["VeloraClient", "VeloraError", "ApiError"]


class VeloraError(Exception):
    pass


class ApiError(VeloraError):
    def __init__(self, status: int, payload: dict[str, Any] | None, message: str = ""):
        self.status = status
        self.payload = payload or {}
        err = self.payload.get("error", {}) if isinstance(self.payload, dict) else {}
        self.code = err.get("code", "api_error")
        self.hint = err.get("hint")
        super().__init__(message or err.get("message") or f"VELORA API error {status}")


class _Base:
    def __init__(self, client: "VeloraClient"):
        self._c = client

    def _req(self, method: str, path: str, **kwargs: Any) -> Any:
        return self._c._request(method, path, **kwargs)


class ModelsApi(_Base):
    def list(self) -> list[dict[str, Any]]:
        return self._req("GET", "/models")

    def get(self, model_id: str) -> dict[str, Any]:
        return self._req("GET", f"/models/{model_id}")

    def status(self) -> dict[str, Any]:
        return self._req("GET", "/models/status")

    def load(self, model_id: str, device: str = "auto") -> dict[str, Any]:
        return self._req("POST", "/models/load", json={"model_id": model_id, "device": device})

    def unload(self) -> dict[str, Any]:
        return self._req("POST", "/models/unload")

    def download(self, model_id: str) -> dict[str, Any]:
        return self._req("POST", f"/models/download/{model_id}")

    def delete(self, model_id: str) -> dict[str, Any]:
        return self._req("DELETE", f"/models/{model_id}")


class VoicesApi(_Base):
    def list(self, kind: str | None = None) -> list[dict[str, Any]]:
        params = {"kind": kind} if kind else None
        return self._req("GET", "/voices", params=params)

    def get(self, voice_id: str) -> dict[str, Any]:
        return self._req("GET", f"/voices/{voice_id}")

    def clone(self, audio_path: str | Path, name: str, language: str = "en", description: str = "") -> dict[str, Any]:
        with open(audio_path, "rb") as fh:
            return self._req(
                "POST",
                "/voices/clone",
                files={"file": (Path(audio_path).name, fh, "application/octet-stream")},
                data={"name": name, "language": language, "description": description},
            )

    def import_reference(self, audio_path: str | Path, name: str, language: str = "en") -> dict[str, Any]:
        with open(audio_path, "rb") as fh:
            return self._req(
                "POST",
                "/voices",
                files={"file": (Path(audio_path).name, fh, "application/octet-stream")},
                data={"name": name, "language": language, "kind": "reference"},
            )

    def update(self, voice_id: str, **fields: Any) -> dict[str, Any]:
        return self._req("PUT", f"/voices/{voice_id}", json=fields)

    def delete(self, voice_id: str) -> dict[str, Any]:
        return self._req("DELETE", f"/voices/{voice_id}")

    def preview(self, voice_id: str, text: str = "", model_id: str | None = None) -> dict[str, Any]:
        return self._req("POST", f"/voices/{voice_id}/preview", json={"text": text, "model_id": model_id})


class SpeechApi(_Base):
    def generate(
        self,
        *,
        text: str,
        voice_id: str | None = None,
        language: str = "en",
        model_id: str | None = None,
        emotion: str = "neutral",
        intensity: float = 0.7,
        instruction: str | None = None,
        pace: float = 1.0,
        seed: int | None = None,
        builtin_voice: str | None = None,
    ) -> dict[str, Any]:
        """Submit an asynchronous speech generation job and return the job record."""
        payload: dict[str, Any] = {
            "text": text,
            "voice_id": voice_id,
            "language": language,
            "model_id": model_id,
            "emotion": emotion,
            "intensity": intensity,
            "instruction": instruction,
            "pace": pace,
            "seed": seed,
            "builtin_voice": builtin_voice,
        }
        return self._req("POST", "/jobs", json={"kind": "speech", "params": payload})

    def speak(self, **kwargs: Any) -> bytes:
        """Synchronous OpenAI-compatible call. Returns audio bytes."""
        payload = {"text": kwargs.pop("text", None), "input": kwargs.pop("input", None), **kwargs}
        payload = {k: v for k, v in payload.items() if v is not None}
        return self._req("POST", "/audio/speech", json=payload, raw=True)


class AssetsApi(_Base):
    def download(self, asset_id: str, output_path: str | Path) -> Path:
        content = self._req("GET", f"/assets/{asset_id}", raw=True)
        target = Path(output_path)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)
        return target

    def info(self, asset_id: str) -> dict[str, Any]:
        return self._req("GET", f"/assets/{asset_id}/info")

    def waveform(self, asset_id: str) -> list[float]:
        return self._req("GET", f"/assets/{asset_id}/waveform")["peaks"]

    def export(self, asset_id: str, fmt: str = "wav", **kwargs: Any) -> dict[str, Any]:
        return self._req("POST", f"/assets/{asset_id}/export", json={"format": fmt, **kwargs})

    def delete(self, asset_id: str) -> dict[str, Any]:
        return self._req("DELETE", f"/assets/{asset_id}")


class JobsApi(_Base):
    def list(self, kind: str | None = None, state: str | None = None) -> list[dict[str, Any]]:
        params = {k: v for k, v in {"kind": kind, "state": state}.items() if v}
        return self._req("GET", "/jobs", params=params or None)

    def get(self, job_id: str) -> dict[str, Any]:
        return self._req("GET", f"/jobs/{job_id}")

    def cancel(self, job_id: str) -> dict[str, Any]:
        return self._req("POST", f"/jobs/{job_id}/cancel")

    def wait(self, job_id: str, timeout: float = 600.0, poll: float = 0.25) -> dict[str, Any]:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            job = self.get(job_id)
            if job["status"] in {"completed", "failed", "cancelled"}:
                return job
            time.sleep(poll)
        raise VeloraError(f"Job {job_id} did not finish within {timeout} seconds.")


class ProjectsApi(_Base):
    def list(self) -> list[dict[str, Any]]:
        return self._req("GET", "/projects")

    def create(self, name: str, kind: str = "dialogue", description: str = "") -> dict[str, Any]:
        return self._req("POST", "/projects", json={"name": name, "kind": kind, "description": description})

    def get(self, project_id: str) -> dict[str, Any]:
        return self._req("GET", f"/projects/{project_id}")

    def delete(self, project_id: str) -> dict[str, Any]:
        return self._req("DELETE", f"/projects/{project_id}")


class DubbingApi(_Base):
    def create_job(self, media_path: str | Path, target_language: str = "es", title: str | None = None) -> dict[str, Any]:
        with open(media_path, "rb") as fh:
            data = {"target_language": target_language}
            if title:
                data["title"] = title
            return self._req(
                "POST",
                "/dubbing/jobs",
                files={"file": (Path(media_path).name, fh, "application/octet-stream")},
                data=data,
            )

    def get_job(self, dubbing_id: str) -> dict[str, Any]:
        return self._req("GET", f"/dubbing/jobs/{dubbing_id}")

    def list_jobs(self) -> list[dict[str, Any]]:
        return self._req("GET", "/dubbing/jobs")

    def transcribe(self, dubbing_id: str, **options: Any) -> dict[str, Any]:
        return self._req("POST", f"/dubbing/jobs/{dubbing_id}/transcribe", json=options)

    def export(self, dubbing_id: str, **options: Any) -> dict[str, Any]:
        return self._req("POST", f"/dubbing/jobs/{dubbing_id}/export", json=options)


class VeloraClient:
    """Client for a running VELORA server.

    The API key is optional on localhost when no keys have been created yet.
    """

    def __init__(self, base_url: str | None = None, api_key: str | None = None, timeout: float = 300.0):
        self.base_url = (base_url or os.environ.get("VELORA_API_URL") or "http://127.0.0.1:8765").rstrip("/")
        self.api_key = api_key or os.environ.get("VELORA_API_KEY")
        self.timeout = timeout
        self._http = httpx.Client(base_url=self.base_url + "/v1", timeout=timeout)
        self.models = ModelsApi(self)
        self.voices = VoicesApi(self)
        self.speech = SpeechApi(self)
        self.assets = AssetsApi(self)
        self.jobs = JobsApi(self)
        self.projects = ProjectsApi(self)
        self.dubbing = DubbingApi(self)

    def _headers(self) -> dict[str, str]:
        return {"X-API-Key": self.api_key} if self.api_key else {}

    def _request(self, method: str, path: str, *, raw: bool = False, **kwargs: Any) -> Any:
        headers = {**self._headers(), **(kwargs.pop("headers", None) or {})}
        try:
            response = self._http.request(method, path, headers=headers, **kwargs)
        except httpx.ConnectError as exc:
            raise VeloraError(
                f"Cannot reach VELORA at {self.base_url}. Start the backend with 'velora-api' or from Developer Hub."
            ) from exc
        if response.status_code >= 400:
            payload: dict[str, Any] = {}
            try:
                payload = response.json()
            except ValueError:
                pass
            raise ApiError(response.status_code, payload, payload.get("error", {}).get("message") if payload else response.text)
        if raw:
            return response.content
        if response.headers.get("content-type", "").startswith("application/json"):
            return response.json()
        return response.text

    # --- top-level helpers --------------------------------------------------
    def health(self) -> dict[str, Any]:
        return self._request("GET", "/health")

    def status(self) -> dict[str, Any]:
        return self._request("GET", "/status")

    def events_url(self) -> str:
        url = self.base_url.replace("http://", "ws://").replace("https://", "wss://") + "/v1/ws"
        return f"{url}?api_key={self.api_key}" if self.api_key else url

    def close(self) -> None:
        self._http.close()

    def __enter__(self) -> "VeloraClient":
        return self

    def __exit__(self, *exc: Any) -> None:
        self.close()
