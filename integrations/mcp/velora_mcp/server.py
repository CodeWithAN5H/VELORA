"""VELORA MCP server (stdio, JSON-RPC 2.0).

Exposes real VELORA API operations to coding agents. Every tool maps to an
actual implemented API call; nothing is simulated.

Environment:
  VELORA_API_URL  default http://127.0.0.1:8765
  VELORA_API_KEY  optional API key when keys are active

Agent configuration example:
  {"mcpServers": {"velora": {"command": "velora-mcp", "env": {"VELORA_API_URL": "http://127.0.0.1:8765"}}}}
"""
from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any, Callable

from velora import ApiError, VeloraClient, VeloraError

PROTOCOL_VERSION = "2024-11-05"
SERVER_INFO = {"name": "velora", "version": "0.1.0"}


def _client() -> VeloraClient:
    return VeloraClient()


def _ok(payload: Any) -> dict[str, Any]:
    text = payload if isinstance(payload, str) else json.dumps(payload, indent=2, ensure_ascii=False, default=str)
    return {"content": [{"type": "text", "text": text}], "isError": False}


def _err(message: str) -> dict[str, Any]:
    return {"content": [{"type": "text", "text": message}], "isError": True}


# --- tool implementations ---------------------------------------------------
def tool_list_models(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.models.list())


def tool_get_model_status(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.models.status())


def tool_load_model(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.models.load(args["model_id"], device=args.get("device", "auto")))


def tool_unload_model(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.models.unload())


def tool_list_voices(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.voices.list(kind=args.get("kind")))


def tool_get_voice(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.voices.get(args["voice_id"]))


def tool_generate_speech(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        job = c.speech.generate(
            text=args["text"],
            voice_id=args.get("voice_id"),
            builtin_voice=args.get("builtin_voice"),
            language=args.get("language", "en"),
            model_id=args.get("model_id"),
            emotion=args.get("emotion", "neutral"),
            intensity=float(args.get("intensity", 0.7)),
            instruction=args.get("instruction"),
            pace=float(args.get("pace", 1.0)),
            seed=args.get("seed"),
        )
        return _ok(job)


def tool_get_generation_job(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        job = c.jobs.get(args["job_id"])
        result = job.get("result") or {}
        if job.get("status") == "completed" and result.get("id"):
            result["audio_download"] = f"/v1/assets/{result['id']}"
        return _ok(job)


def tool_cancel_generation_job(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.jobs.cancel(args["job_id"]))


def tool_list_projects(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.projects.list())


def tool_create_dubbing_job(args: dict[str, Any]) -> dict[str, Any]:
    media_path = Path(args["media_path"])
    if not media_path.exists():
        return _err(f"Media file not found: {media_path}")
    with _client() as c:
        return _ok(c.dubbing.create_job(media_path, target_language=args.get("target_language", "es"), title=args.get("title")))


def tool_get_dubbing_job(args: dict[str, Any]) -> dict[str, Any]:
    with _client() as c:
        return _ok(c.dubbing.get_job(args["dubbing_id"]))


TOOLS: list[dict[str, Any]] = [
    {
        "name": "list_models",
        "description": "List local VELORA models with install/load status and capabilities.",
        "inputSchema": {"type": "object", "properties": {}},
        "handler": tool_list_models,
    },
    {
        "name": "get_model_status",
        "description": "Get the loaded model, GPU VRAM and CUDA status.",
        "inputSchema": {"type": "object", "properties": {}},
        "handler": tool_get_model_status,
    },
    {
        "name": "load_model",
        "description": "Load an installed model (unloads the current model first).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "model_id": {"type": "string"},
                "device": {"type": "string", "enum": ["auto", "cpu", "cuda"], "default": "auto"},
            },
            "required": ["model_id"],
        },
        "handler": tool_load_model,
    },
    {
        "name": "unload_model",
        "description": "Unload the currently loaded model and free GPU memory.",
        "inputSchema": {"type": "object", "properties": {}},
        "handler": tool_unload_model,
    },
    {
        "name": "list_voices",
        "description": "List voice profiles in the local voice library.",
        "inputSchema": {"type": "object", "properties": {"kind": {"type": "string", "enum": ["reference", "cloned", "trained"]}}},
        "handler": tool_list_voices,
    },
    {
        "name": "get_voice",
        "description": "Get one voice profile by id.",
        "inputSchema": {"type": "object", "properties": {"voice_id": {"type": "string"}}, "required": ["voice_id"]},
        "handler": tool_get_voice,
    },
    {
        "name": "generate_speech",
        "description": "Submit a speech generation job. Returns a job id; poll it with get_generation_job.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "text": {"type": "string"},
                "voice_id": {"type": "string"},
                "builtin_voice": {"type": "string"},
                "language": {"type": "string", "default": "en"},
                "model_id": {"type": "string"},
                "emotion": {"type": "string", "default": "neutral"},
                "intensity": {"type": "number", "default": 0.7},
                "instruction": {"type": "string"},
                "pace": {"type": "number", "default": 1.0},
                "seed": {"type": "integer"},
            },
            "required": ["text"],
        },
        "handler": tool_generate_speech,
    },
    {
        "name": "get_generation_job",
        "description": "Get job status, progress and result (audio asset id and download path).",
        "inputSchema": {"type": "object", "properties": {"job_id": {"type": "string"}}, "required": ["job_id"]},
        "handler": tool_get_generation_job,
    },
    {
        "name": "cancel_generation_job",
        "description": "Cancel a queued or running job.",
        "inputSchema": {"type": "object", "properties": {"job_id": {"type": "string"}}, "required": ["job_id"]},
        "handler": tool_cancel_generation_job,
    },
    {
        "name": "list_projects",
        "description": "List dialogue and dubbing projects.",
        "inputSchema": {"type": "object", "properties": {}},
        "handler": tool_list_projects,
    },
    {
        "name": "create_dubbing_job",
        "description": "Import a local video/audio file into VELORA Dubbing Studio and return the dubbing job.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "media_path": {"type": "string", "description": "Absolute path to a video or audio file on this machine"},
                "target_language": {"type": "string", "default": "es"},
                "title": {"type": "string"},
            },
            "required": ["media_path"],
        },
        "handler": tool_create_dubbing_job,
    },
    {
        "name": "get_dubbing_job",
        "description": "Get a dubbing job with its status and segments.",
        "inputSchema": {"type": "object", "properties": {"dubbing_id": {"type": "string"}}, "required": ["dubbing_id"]},
        "handler": tool_get_dubbing_job,
    },
]
TOOLS_BY_NAME: dict[str, Callable[[dict[str, Any]], dict[str, Any]]] = {t["name"]: t["handler"] for t in TOOLS}


def handle_request(message: dict[str, Any]) -> dict[str, Any] | None:
    method = message.get("method", "")
    msg_id = message.get("id")
    params = message.get("params") or {}
    if method.startswith("notifications/"):
        return None
    if method == "initialize":
        result = {
            "protocolVersion": params.get("protocolVersion", PROTOCOL_VERSION),
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": SERVER_INFO,
        }
        return {"jsonrpc": "2.0", "id": msg_id, "result": result}
    if method == "ping":
        return {"jsonrpc": "2.0", "id": msg_id, "result": {}}
    if method == "tools/list":
        tools = [{"name": t["name"], "description": t["description"], "inputSchema": t["inputSchema"]} for t in TOOLS]
        return {"jsonrpc": "2.0", "id": msg_id, "result": {"tools": tools}}
    if method == "tools/call":
        name = params.get("name")
        arguments = params.get("arguments") or {}
        handler = TOOLS_BY_NAME.get(name)
        if handler is None:
            return {"jsonrpc": "2.0", "id": msg_id, "error": {"code": -32602, "message": f"Unknown tool: {name}"}}
        try:
            result = handler(arguments)
        except ApiError as exc:
            result = _err(f"VELORA API error {exc.status} ({exc.code}): {exc}" + (f" Hint: {exc.hint}" if exc.hint else ""))
        except VeloraError as exc:
            result = _err(str(exc))
        except KeyError as exc:
            result = _err(f"Missing required argument: {exc}")
        except Exception as exc:  # noqa: BLE001
            result = _err(f"{type(exc).__name__}: {exc}")
        return {"jsonrpc": "2.0", "id": msg_id, "result": result}
    if msg_id is None:
        return None
    return {"jsonrpc": "2.0", "id": msg_id, "error": {"code": -32601, "message": f"Method not found: {method}"}}


def main() -> None:
    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        try:
            message = json.loads(line)
        except json.JSONDecodeError:
            response = {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}}
        else:
            response = handle_request(message)
        if response is not None:
            sys.stdout.write(json.dumps(response) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
