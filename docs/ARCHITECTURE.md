# Architecture

VELORA is a monorepo with one Python engine and several front doors. The engine
does not import Flutter, and the desktop app does not import Python. They talk
over the local REST API.

## Folder layout

```text
VELORA/
├── core/velora_core/            Python engine package
│   ├── config.py                AppSettings, storage paths
│   ├── context.py               VeloraApp: builds and wires all services
│   ├── errors.py                Structured error types and HTTP status mapping
│   ├── audio/                   FFmpeg wrapper, processor, WAV I/O, waveform peaks
│   ├── audio_workshop/          Trim, silence removal, normalize, convert, stitch, batch
│   ├── dubbing/                 adapters.py (ASR, diarization, translation), service.py
│   ├── expression/              Emotion presets and capability-based controls
│   ├── generation/              jobs.py (queue), service.py (cues, synthesis, export)
│   ├── model_adapters/          base, catalog, piper, voxcpm, maya
│   ├── model_manager/           Downloads, verification, load/unload, GPU probe
│   ├── projects/                Dialogue projects, scenes, characters, lines
│   ├── security/                API key hashing and verification
│   ├── storage/                 SQLite database and migrations, paths, backups
│   ├── training/                Dataset validation and manifest export
│   └── voice_manager/           Voice profiles, quality checks, previews
├── services/api/velora_api/     FastAPI app, routes, schemas
├── apps/desktop/                Flutter Windows app
├── apps/cli/velora_cli/         CLI (uses the Python SDK)
├── sdk/python/velora/           Python SDK
├── integrations/mcp/velora_mcp/ MCP stdio server (uses the Python SDK)
├── tests/                       pytest suite
├── scripts/smoke_test.py        Real Piper smoke test
├── docs/                        Documentation
├── design/                      Approved design assets and prototypes (reference only)
└── packaging/                   Release notes and future packaging files
```

## Layers

1. **Storage** (`storage/`) owns SQLite and all file paths. Each storage category
   resolves through `StorageManager`. Database rows keep paths relative to their
   category, so a category can move without breaking records.
2. **Engine services** (`model_manager`, `voice_manager`, `generation`,
   `projects`, `dubbing`, `audio_workshop`, `training`) contain the logic and do
   not know about HTTP.
3. **API** (`velora_api`) validates requests, calls the engine and maps errors to
   HTTP status codes.
4. **Clients**: Flutter app, Python SDK, CLI and MCP server all use the same
   `/v1` API.

`VeloraApp` in `core/velora_core/context.py` is the composition root. It builds
the settings, storage, database, model manager, voice manager, generation
service, job queue, and the other services. One instance runs per API server.

## Model adapters

`model_adapters/base.py` defines `ModelSpec`, `ModelCapabilities` and the adapter
interface. `catalog.py` lists the built-in models. Each adapter declares what it
really supports:

| Field | Meaning |
| --- | --- |
| `supports_text_to_speech` | Can synthesize speech |
| `supports_zero_shot_cloning` | Can use a reference clip at generation time |
| `supports_voice_design` | Can design a voice from a description |
| `supports_emotion_control` | Emotion presets change the output |
| `supports_style_instructions` | Free-text delivery instruction changes the output |
| `supports_pause_cues` | Text cues such as `[pause 300ms]` work |
| `supports_emphasis` | Emphasis control works |
| `supports_pace_control` | Speaking pace changes the output |
| `supports_streaming` | Engine can stream audio |
| `supports_fine_tuning` | Upstream offers a usable fine-tuning path |
| `output_sample_rates` | Sample rates the engine produces |
| `supported_languages` | Language codes the engine accepts |
| `builtin_voices` | Names of built-in voices (empty for Piper) |

The generation service checks every requested control against these fields. An
unsupported control returns error `capability_error` (HTTP 422); it is never
silently ignored.

The model manager loads one model at a time. Loading a new model unloads the
current one first. It reads GPU state with `nvidia-smi` when available. Adapters
report `environment_ready` and a reason, such as a missing Python package, missing
weights, or an unsupported platform. Unavailable engines return
`engine_unavailable` (HTTP 503) with a hint.

## Generation pipeline

1. `SpeechRequest` is validated against the model's capabilities.
2. Text is split into segments at line breaks. Cues in the text are parsed:
   - `[pause 300ms]`, `[pause 0.4s]` — insert a pause. Without a unit the cue is
     literal text.
   - `[calm]` (any emotion preset name) — set the emotion for the next segment.
   - `[breath]` — insert a short breath gap.
   - `[emphasis]...[/emphasis]` — mark emphasis where the model supports it.
3. Each segment is synthesized by the adapter. Pace is applied with FFmpeg
   `atempo`, which keeps the pitch.
4. Segments are joined with gaps. The last segment has no trailing gap.
5. Optional mastering: silence trim, then FFmpeg `loudnorm` (EBU R128) adds
   loudness normalization. The output is stored as a WAV asset.
6. The job queue runs work in a background thread. Progress, result and errors
   are stored in SQLite. Events are sent to WebSocket subscribers at `/v1/ws`.

## Job queue

`generation/jobs.py` has a FIFO queue with a limit (`VELORA_MAX_QUEUE_SIZE`,
default 4). Each job has `status` (`queued`, `running`, `completed`, `failed`,
`cancelled`), `progress`, `message`, `result` and `error`. Speech, voice preview,
line, batch, dubbing segment and dubbing batch work all run as jobs.

## Dubbing pipeline

`dubbing/service.py` keeps one record per import with steps:

1. Import media, probe it with FFprobe, render a preview frame with FFmpeg.
2. Extract a 16 kHz mono WAV for analysis.
3. Transcribe (faster-whisper adapter, optional word timestamps).
4. Diarize (pyannote adapter; a single-speaker fallback labels all segments
   `Speaker 1` and says so).
5. Translate (adapters: local OpenAI-compatible LLM, Argos, identity/manual).
6. Assign a voice profile per speaker, per segment.
7. Synthesize segments as jobs. Optional tempo fit in the range 0.75x–1.35x
   with pitch kept.
8. Mix generated dialogue with the original audio lowered by a gain in dB.
9. Export subtitles (SRT or VTT) and the final media with FFmpeg.

Missing tools return an explicit error with a hint. Nothing is simulated.

## Desktop app

`apps/desktop/lib` is plain Flutter (no WebView):

- `main.dart` — entry, launch intro, app shell.
- `screens/` — launch intro, shell, and one file per screen.
- `services/api_client.dart` — typed HTTP and WebSocket client.
- `services/audio_service.dart` — audio playback.
- `state/app_state.dart` — shared state.
- `theme/velora.dart`, `widgets/velora_widgets.dart` — design tokens and widgets.

The theme, colors, typography and layout follow `design/`. The HTML prototypes
in `design/` are references only and are not shipped in the app.

## Security

- The server binds to `127.0.0.1:8765` by default. Binding to a non-local address
  requires `VELORA_ALLOW_REMOTE_NETWORK=true`.
- Auth modes: `auto` (default: require a key when at least one active key
  exists), `required` (always require a key on protected routes), `off` (no auth,
  local development only).
- In `required` mode with no active key, a localhost client may `POST /v1/keys`
  once to create the first key.
- Keys are random, shown once, and stored only as PBKDF2-SHA256 hashes.
- Uploads are checked for allowed extensions and stored under generated names.
- Request logs store method, path, status, latency and client. Request bodies are
  not logged. Optional redaction of text in logs is a preference.

## Error model

All errors use the same body:

```json
{"error": {"code": "not_found", "message": "Voice not found.", "hint": null, "details": {}}}
```

| Code | HTTP | When |
| --- | --- | --- |
| `validation_error` | 422 | Bad request body or parameters |
| `not_found` | 404 | Unknown id |
| `model_not_installed` | 409 | Model weights are missing |
| `engine_unavailable` | 503 | Package, weights or platform missing |
| `capability_error` | 422 | Model does not support a requested control |
| `audio_processing_error` | 422 | FFmpeg or audio problem |
| `auth_error` | 401 | Missing or bad API key |
| `internal_error` | 500 | Unexpected failure |

Each error has a stable `code`, a readable `message` and an optional `hint`.
