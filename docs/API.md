# API Reference

VELORA runs an HTTP API on `http://127.0.0.1:8765` with all routes under `/v1`.

- Interactive docs: `/docs` (Swagger UI) and `/redoc`.
- OpenAPI schema: `/openapi.json`.
- WebSocket events: `ws://127.0.0.1:8765/v1/ws`.
- Start the server: `velora-api` or `velora serve`.

The OpenAPI schema is always the source of truth for exact fields. This page
summarizes the routes and common contracts.

## Authentication

| Mode | Behavior |
| --- | --- |
| `auto` (default) | No key needed until at least one active key exists; then protected routes need a key |
| `required` | Protected routes always need a key |
| `off` | No authentication (local development only) |

Set the mode with `VELORA_AUTH_MODE`. Send a key in either header:

```http
X-API-Key: vlr_...
Authorization: Bearer vlr_...
```

Open routes: `GET /v1/health`, `/docs`, `/redoc`, `/openapi.json`, `/v1/ws`.

Bootstrap in `required` mode: while no active key exists, a localhost client may
`POST /v1/keys` to create the first key. After that, key management needs a key.

WebSocket auth: pass `?api_key=vlr_...` or the `X-API-Key` header. A bad key
closes the socket with code `4401`.

## Error format

```json
{"error": {"code": "not_found", "message": "Voice not found.", "hint": null, "details": {}}}
```

| Code | HTTP | When |
| --- | --- | --- |
| `validation_error` | 422 | Bad body or parameters |
| `not_found` | 404 | Unknown id |
| `model_not_installed` | 409 | Weights missing |
| `engine_unavailable` | 503 | Package, weights or platform missing |
| `capability_error` | 422 | Model does not support the control |
| `audio_processing_error` | 422 | FFmpeg or audio failure |
| `auth_error` | 401 | Missing or bad key |
| `method_not_allowed` | 405 | Wrong method |
| `internal_error` | 500 | Unexpected failure |

Every response carries `X-Velora-Version: 0.1.0`.

## System

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/v1/health` | `status`, `product`, `version`, `auth_required`, `started_at` |
| GET | `/v1/status` | Models, jobs, FFmpeg, storage, voice count, auth |
| GET | `/v1/gpu` | GPU, CUDA and FFmpeg state |
| GET | `/v1/settings` | `prefs`, `storage`, `storage_overrides`, `launch` |
| PUT | `/v1/settings` | Body `{"prefs": {...}, "storage": {"models": "D:/..."}}` |
| GET | `/v1/storage` | `locations`, `overrides`, `home` |
| PUT | `/v1/storage` | Body `{"storage": {"models": "D:/..."}}`; empty string resets |
| POST | `/v1/backups` | Query `label`, `include_generated` |
| GET | `/v1/backups` | List: `filename`, `size_bytes`, `modified`, `created_at` |
| POST | `/v1/backups/{filename}/restore` | Makes a `pre-restore` copy first |
| GET | `/v1/emotions` | Emotion presets |
| GET | `/v1/expression/controls` | Query `model_id` (optional); controls and emotions for the model |

Emotion ids: `neutral`, `happy`, `sad`, `angry`, `calm`, `whispering`, `fearful`,
`dramatic`, `sarcastic`. Style presets: `cinematic_narration`,
`conversational_studio`, `crisp_technical`, `hushed_close_mic`.

## Models

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/v1/models` | Catalog with `installed`, `status`, `environment_ready`, capabilities, download state |
| GET | `/v1/models/status` | Loaded model, GPU, CUDA |
| POST | `/v1/models/load` | `{"model_id": "...", "device": "auto"}`; unloads the current model first |
| POST | `/v1/models/unload` | Unload the current model |
| POST | `/v1/models/download/{model_id}` | Start a background download (202) |
| POST | `/v1/models/download/{model_id}/cancel` | Cancel the download |
| GET | `/v1/models/{model_id}` | One model |
| GET | `/v1/models/{model_id}/training-requirements` | Fine-tuning requirements and machine check |
| DELETE | `/v1/models/{model_id}` | Delete installed weights |

Model `status` values include `not_installed`, `downloading`, `installed`,
`unavailable` and `error`. Capabilities use `supports_*` keys, plus
`builtin_voices` and `supported_languages`.

Load response example:

```json
{"model_id": "piper-en-us-lessac-medium", "engine": "piper", "loaded": true,
 "environment_ready": true, "environment_reason": "ready", "device": "cpu",
 "load_seconds": 2.87}
```

## Speech, jobs and assets

| Method | Path | Notes |
| --- | --- | --- |
| POST | `/v1/audio/speech` | Synchronous speech. Returns audio bytes, or a job (202) when `async_mode` is true |
| POST | `/v1/jobs` | Create a job: `{"kind": "speech", "params": {...}}` (202) |
| GET | `/v1/jobs` | Query `kind`, `state`, `limit` (max 200) |
| GET | `/v1/jobs/{job_id}` | Job state, progress, result or error |
| POST | `/v1/jobs/{job_id}/cancel` | Cancel a queued or running job |
| GET | `/v1/jobs/{job_id}/audio` | Download the audio from a completed job |
| GET | `/v1/assets/{asset_id}` | Download an audio asset |
| GET | `/v1/assets/{asset_id}/info` | Asset metadata |
| GET | `/v1/assets/{asset_id}/waveform` | Query `buckets` (16–800); returns `{"peaks": [...]}` |
| DELETE | `/v1/assets/{asset_id}` | Delete an asset |
| POST | `/v1/assets/{asset_id}/export` | Export to another format (201) |
| GET | `/v1/history` | Recent generations; query `limit` |

### Speech request fields

`POST /v1/audio/speech` and `params` of `POST /v1/jobs` accept:

| Field | Default | Notes |
| --- | --- | --- |
| `text` (or `input`) | required | Cue tags allowed |
| `model_id` (or `model`) | loaded or first installed | Model id |
| `voice_id` | none | Voice profile id |
| `builtin_voice` (or `voice`) | none | Built-in voice name; `voice` resolves to a profile id first, then a built-in name |
| `language` | `en` | Language code |
| `emotion` | `neutral` | Needs `supports_emotion_control` |
| `intensity` | `0.7` | 0.0–1.0 |
| `style` | none | Style preset name |
| `instruction` | none | Needs `supports_style_instructions` |
| `pace` | `1.0` | 0.5–2.0; needs `supports_pace_control` |
| `pause_ms` | model default | 0–10000; gap between segments with no pause cue |
| `emphasis` | `false` | Needs `supports_emphasis` |
| `seed` | none | Integer |
| `cfg_value` | `2.0` | 1.0–4.0 |
| `inference_timesteps` | `10` | 4–32 |
| `auto_master` | `true` | Loudness normalization to about −16 LUFS |
| `trim_silence` | `true` | Trim leading and trailing silence |
| `device` | `auto` | `auto`, `cpu`, `cuda` |
| `response_format` | `wav` | `wav`, `mp3`, `flac`, `ogg` (sync endpoint) |
| `async_mode` | `false` | Sync endpoint returns a job (202) when true |

OpenAI-compatible fields are aliases: `input`, `model`, `voice`,
`response_format`. The native fields stay the recommended API.

Sync response headers: `X-Velora-Asset-Id`, `X-Velora-Duration`,
`X-Velora-Model`, `X-Velora-RTF`.

Job fields: `id`, `kind`, `status` (`queued`, `running`, `completed`, `failed`,
`cancelled`), `progress` (0–100), `message`, `params`, `result`, `error`,
`created_at`, `started_at`, `finished_at`. For a completed speech job,
`result.id` is the asset id, with `duration`, `sample_rate`, `rtf` and `meta`.

Asset fields: `id`, `filename`, `path`, `media_type`, `duration`, `sample_rate`,
`channels`, `size_bytes`, `kind`, `meta`, `created_at`.

Export body:

```json
{"format": "mp3", "sample_rate": 48000, "channels": 2, "bitrate": "192k",
 "normalize_lufs": -16.0, "filename": "out.mp3"}
```

### Text cues

| Cue | Effect |
| --- | --- |
| `[pause 300ms]`, `[pause 0.4s]` | Pause after the previous segment. No unit means literal text |
| `[breath]` | Short breath gap after the previous segment |
| `[calm]`, `[happy]`, ... | Set emotion for the next segment (model must support emotion control) |
| `[emphasis]...[/emphasis]` | Emphasis on a span (model must support emphasis) |

A line break starts a new segment. The last segment has no trailing gap. Without
a pause cue, the gap is `pause_ms` or the model default.

## Voices

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/v1/voices` | Query `kind`, `q` |
| POST | `/v1/voices` | Multipart `file`, `name`, `language`, `kind=reference`; creates a reference profile |
| POST | `/v1/voices/clone` | Multipart `file`, `name`, `language`, `description`; zero-shot clone profile |
| GET | `/v1/voices/{voice_id}` | One profile |
| PUT | `/v1/voices/{voice_id}` | Update `name`, `language`, `description`, `tags`, `model_id` |
| DELETE | `/v1/voices/{voice_id}` | Delete profile and its files |
| POST | `/v1/voices/{voice_id}/references` | Add another reference clip |
| GET | `/v1/voices/{voice_id}/references` | List reference clips |
| GET | `/v1/voices/{voice_id}/audio` | Download the reference audio |
| GET | `/v1/voices/{voice_id}/waveform` | Reference waveform peaks |
| POST | `/v1/voices/{voice_id}/preview` | Generate a preview (202 job); body `text`, `model_id`, `language` |

Voice fields: `id`, `name`, `kind` (`reference`, `cloned`, `trained`),
`language`, `description`, `tags`, `reference_duration`, `has_reference`,
`reference_path`, `validation_status` (`verified`, `needs_review`),
`validation_message`, `model_id`, `created_at`, `updated_at`.

## Dialogue Studio

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/v1/projects` | Query `kind` |
| POST | `/v1/projects` | `{"name": "...", "kind": "dialogue", "description": ""}` |
| GET | `/v1/projects/{project_id}` | Project with scenes and characters |
| PATCH | `/v1/projects/{project_id}` | Update name or description |
| DELETE | `/v1/projects/{project_id}` | Delete a project |
| POST | `/v1/projects/{project_id}/scenes` | `{"title": "..."}` |
| GET | `/v1/scenes/{scene_id}` | Scene with lines |
| DELETE | `/v1/scenes/{scene_id}` | Delete a scene |
| POST | `/v1/projects/{project_id}/characters` | `{"name": "...", "voice_id": null, "notes": "", "color": null}` |
| PATCH | `/v1/characters/{character_id}` | Update name, voice, color |
| DELETE | `/v1/characters/{character_id}` | Delete a character |
| POST | `/v1/scenes/{scene_id}/lines` | Add a line: `text`, `character_id`, `voice_id`, `emotion`, `instruction` |
| PATCH | `/v1/lines/{line_id}` | Update a line |
| DELETE | `/v1/lines/{line_id}` | Delete a line |
| POST | `/v1/lines/{line_id}/generate` | Generate one line (202 job); query `model_id` |
| POST | `/v1/scenes/{scene_id}/generate` | Generate all lines in the scene (202 job); query `model_id` |
| POST | `/v1/scenes/{scene_id}/export` | Stitch generated lines (201); query `gap_ms` (default 350), `filename` |

## Dubbing Studio

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/v1/dubbing/jobs` | List jobs |
| POST | `/v1/dubbing/jobs` | Multipart `file`, `target_language` (default `es`), `title` (201) |
| GET | `/v1/dubbing/jobs/{dubbing_id}` | Job with segments |
| DELETE | `/v1/dubbing/jobs/{dubbing_id}` | Delete a job |
| GET | `/v1/dubbing/jobs/{dubbing_id}/preview` | PNG frame of the source video |
| POST | `/v1/dubbing/jobs/{dubbing_id}/extract` | Extract analysis audio |
| POST | `/v1/dubbing/jobs/{dubbing_id}/transcribe` | 202 job; body `language`, `word_timestamps`, `model_size`, `engine` |
| POST | `/v1/dubbing/jobs/{dubbing_id}/diarize` | Body `engine` (optional) |
| POST | `/v1/dubbing/jobs/{dubbing_id}/translate` | 202 job; body `target_language`, `provider` |
| POST | `/v1/dubbing/jobs/{dubbing_id}/segments` | Add a segment manually (201): `start`, `end`, `text`, `speaker`, `translated_text` |
| POST | `/v1/dubbing/jobs/{dubbing_id}/assign-voice` | `{"speaker": "...", "voice_id": "...", "character_name": "..."}` |
| PATCH | `/v1/dubbing/segments/{segment_id}` | Update timing, speaker, character, voice, text, translation, emotion, instruction |
| DELETE | `/v1/dubbing/segments/{segment_id}` | Delete a segment |
| POST | `/v1/dubbing/segments/{segment_id}/generate` | 202 job; query `model_id`, `auto_fit` |
| POST | `/v1/dubbing/jobs/{dubbing_id}/generate` | 202 job; body `{"model_id": null, "auto_fit": false}` |
| POST | `/v1/dubbing/jobs/{dubbing_id}/mix` | Query `original_gain_db` (−12), `dialogue_gain_db` (0) |
| GET | `/v1/dubbing/jobs/{dubbing_id}/subtitles` | Query `fmt` (`srt`/`vtt`), `use_translation` (true) |
| PUT | `/v1/dubbing/jobs/{dubbing_id}/subtitles` | Body `{"content": "...", "fmt": "srt"}` |
| POST | `/v1/dubbing/jobs/{dubbing_id}/export` | 201; body `original_gain_db`, `include_subtitles`, `audio_format`, `filename` |

See [DUBBING_GUIDE.md](DUBBING_GUIDE.md) for the full workflow and limits.

## Audio Workshop

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/v1/workshop` | List clips |
| POST | `/v1/workshop/import` | Multipart `file` (201) |
| GET | `/v1/workshop/{asset_id}` | Details, metrics (LUFS, peak, RMS, clipping), silence gaps, waveform |
| POST | `/v1/workshop/{asset_id}/process` | 201; trim, silence removal, normalize, fade, convert |
| POST | `/v1/workshop/stitch` | 201; `asset_ids`, `gap_ms`, `output_format`, `filename` |
| POST | `/v1/workshop/batch` | Process many clips with the same options |

Process body:

```json
{"trim_start": 0.5, "trim_end": 4.0, "remove_silence": false,
 "silence_threshold_db": -44.0, "min_silence_ms": 250.0,
 "target_lufs": -16.0, "normalize_peak_db": null,
 "fade_in_ms": 0.0, "fade_out_ms": 0.0,
 "output_format": "wav", "sample_rate": null, "channels": null, "filename": null}
```

## Developer Hub

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/v1/keys` | Key metadata only: `id`, `name`, `prefix`, dates, `revoked` |
| POST | `/v1/keys` | `{"name": "..."}`; response includes `key` (the secret, shown once), `id`, `name`, `prefix` |
| POST | `/v1/keys/{key_id}/revoke` | Revoke a key |
| DELETE | `/v1/keys/{key_id}` | Delete the key record |
| GET | `/v1/logs` | Recent request logs; query `limit` (default 100) |
| DELETE | `/v1/logs` | Clear request logs |
| GET | `/v1/developer` | Server URL, SDK/CLI/MCP info and config snippets |

Log item fields: `id`, `created_at`, `method`, `path`, `status_code`,
`duration_ms`, `client`.

## Training

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/v1/training/requirements` | Query `model_id`; requirements and machine check |
| GET | `/v1/training/datasets` | Validated datasets |
| POST | `/v1/training/datasets` | Multipart `files`; validates clips and makes a JSONL manifest (201) |
| GET | `/v1/training/datasets/{dataset_id}` | Dataset report |
| POST | `/v1/training/start` | Gated by model support and GPU memory; this build reports honestly that training execution is not enabled |

## WebSocket

Connect to `/v1/ws` (add `?api_key=...` when keys are active).

- First message: `{"event": "status", "data": {"loaded_model_id", "gpu", "active_jobs"}}`.
- Then events: `{"event": "...", "data": {...}, "ts": "..."}` for job progress,
  job end and model load/download changes.
- If no event arrives in 20 seconds, the server sends `{"event": "ping", "data": {}}`.

## Examples

### cURL: generate and download

```bash
curl -X POST http://127.0.0.1:8765/v1/audio/speech \
  -H "Content-Type: application/json" \
  -d '{"text": "Welcome to VELORA.", "response_format": "wav"}' \
  -o welcome.wav
```

### cURL: async job

```bash
curl -X POST http://127.0.0.1:8765/v1/jobs \
  -H "Content-Type: application/json" \
  -d '{"kind": "speech", "params": {"text": "Hello world.", "language": "en"}}'

curl http://127.0.0.1:8765/v1/jobs/<job_id>
curl -o out.wav http://127.0.0.1:8765/v1/assets/<asset_id>
```

### OpenAI-compatible client

Point a compatible client at `http://127.0.0.1:8765/v1`, set the `model` field
to a VELORA model id, and set the key header to your VELORA API key. Only
`POST /v1/audio/speech` is OpenAI-compatible; other OpenAI endpoints do not exist.
