# MCP Server

`velora-mcp` is a local Model Context Protocol server over stdio. It exposes
real VELORA API operations as tools so coding agents can use VELORA as a local
speech service. It does not simulate anything: each tool calls the API through
the Python SDK.

## Requirements

- VELORA installed (`pip install -e .`), which provides `velora-mcp`.
- A running VELORA API at `VELORA_API_URL` (default `http://127.0.0.1:8765`).
- If API keys exist, set `VELORA_API_KEY`.

The MCP server uses the Python SDK and needs a local agent on the same machine.
A cloud agent cannot reach your localhost without an explicit secure bridge.

## Environment

| Variable | Default | Purpose |
| --- | --- | --- |
| `VELORA_API_URL` | `http://127.0.0.1:8765` | API address |
| `VELORA_API_KEY` | none | API key when keys are active |

## Agent configuration

Most MCP clients accept a JSON block like this:

```json
{
  "mcpServers": {
    "velora": {
      "command": "velora-mcp",
      "env": {
        "VELORA_API_URL": "http://127.0.0.1:8765"
      }
    }
  }
}
```

If `velora-mcp` is not on the client's PATH, use the full path to the executable
in your environment, for example
`D:/ANSH SINGH/VIBE CODING/VELORA/.venv/Scripts/velora-mcp.exe`.

Example for an agent that accepts a command and args list:

```json
{
  "command": "C:/path/to/VELORA/.venv/Scripts/velora-mcp.exe",
  "args": [],
  "env": {
    "VELORA_API_URL": "http://127.0.0.1:8765",
    "VELORA_API_KEY": "vlr_..."
  }
}
```

## Protocol

- Transport: stdio, newline-delimited JSON-RPC 2.0.
- Protocol version: `2024-11-05`.
- Server info: `{"name": "velora", "version": "0.1.0"}`.
- Methods: `initialize`, `ping`, `tools/list`, `tools/call`.
- Notifications (methods starting with `notifications/`) get no reply.
- Tool results use `{"content": [{"type": "text", "text": "..."}], "isError": false}`.
  API errors return `isError: true` with status, code and hint in the text.
- Unknown tools return JSON-RPC error `-32602`.

## Tools (12)

| Tool | Arguments | Calls |
| --- | --- | --- |
| `list_models` | none | `GET /v1/models` |
| `get_model_status` | none | `GET /v1/models/status` |
| `load_model` | `model_id`, `device` (`auto`/`cpu`/`cuda`) | `POST /v1/models/load` |
| `unload_model` | none | `POST /v1/models/unload` |
| `list_voices` | `kind` (optional) | `GET /v1/voices` |
| `get_voice` | `voice_id` | `GET /v1/voices/{id}` |
| `generate_speech` | `text`, `voice_id`, `builtin_voice`, `language`, `model_id`, `emotion`, `intensity`, `instruction`, `pace`, `seed` | `POST /v1/jobs` |
| `get_generation_job` | `job_id` | `GET /v1/jobs/{id}` (adds `audio_download` when complete) |
| `cancel_generation_job` | `job_id` | `POST /v1/jobs/{id}/cancel` |
| `list_projects` | none | `GET /v1/projects` |
| `create_dubbing_job` | `media_path`, `target_language`, `title` | `POST /v1/dubbing/jobs` |
| `get_dubbing_job` | `dubbing_id` | `GET /v1/dubbing/jobs/{id}` |

`generate_speech` returns a job id. Poll it with `get_generation_job`. When the
job is `completed`, `result.id` is the audio asset id and `result.audio_download`
is `/v1/assets/<id>`. Download the audio with the SDK or CLI, or a plain HTTP GET
to `VELORA_API_URL + result.audio_download` with your API key header.

`create_dubbing_job` reads a file on the machine where `velora-mcp` runs. A
missing file returns `isError: true` with "Media file not found".

## Agent workflow example

```text
1. list_models            -> piper-en-us-lessac-medium (installed, ready)
2. load_model             -> {"model_id": "piper-en-us-lessac-medium", "loaded": true}
3. generate_speech        -> {"text": "Hello from an agent.", ...} -> job "job_..."
4. get_generation_job     -> status "completed", result.id "asset_...",
                             result.audio_download "/v1/assets/asset_..."
5. GET audio_download     -> WAV bytes
```

## Manual test

```bash
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' \
  | velora-mcp
```

The test suite (`tests/test_integrations.py`) covers `initialize`, `tools/list`
and a `tools/call` for `list_models` against a live server.

## Limits

- Only the 12 tools above exist. There is no arbitrary URL fetch and no file
  write tool except the VELORA operations themselves.
- `create_dubbing_job` accepts a path on the local disk. Only pass files you
  choose.
- Tools that need an uninstalled engine return the API error and hint as tool
  text.
