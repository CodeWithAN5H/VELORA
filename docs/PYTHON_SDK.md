# Python SDK

The `velora` Python package is a thin typed client over the local REST API. It
needs a running server (`velora-api`). It does not start the server itself.

## Install

```bash
pip install -e .
```

For external projects:

```bash
pip install /path/to/VELORA
```

## Connect

```python
from velora import VeloraClient, ApiError, VeloraError

client = VeloraClient("http://127.0.0.1:8765")          # explicit URL
client = VeloraClient(api_key="vlr_...")                 # key from Developer Hub
```

- Default URL: `VELORA_API_URL` or `http://127.0.0.1:8765`.
- Default key: `VELORA_API_KEY`. The key is optional on localhost until you
  create the first key.
- `VeloraClient` is a context manager and closes its HTTP pool.

## Areas of the client

| Attribute | Methods |
| --- | --- |
| `client.health()` | `GET /v1/health` |
| `client.status()` | `GET /v1/status` |
| `client.models` | `list()`, `get(id)`, `status()`, `load(id, device="auto")`, `unload()`, `download(id)`, `delete(id)` |
| `client.voices` | `list(kind=None)`, `get(id)`, `clone(path, name, language, description)`, `import_reference(path, name, language)`, `update(id, **fields)`, `delete(id)`, `preview(id, text, model_id)` |
| `client.speech` | `generate(...)`, `speak(**kwargs)` |
| `client.assets` | `download(asset_id, path)`, `info(asset_id)`, `waveform(asset_id)`, `export(asset_id, fmt, **kwargs)`, `delete(asset_id)` |
| `client.jobs` | `list(kind, state)`, `get(id)`, `cancel(id)`, `wait(id, timeout, poll)` |
| `client.projects` | `list()`, `create(name, kind, description)`, `get(id)`, `delete(id)` |
| `client.dubbing` | `create_job(media_path, target_language, title)`, `get_job(id)`, `list_jobs()`, `transcribe(id, **options)`, `export(id, **options)` |

`client.events_url()` returns the WebSocket URL for job and model events.

## Generate speech

`client.speech.generate(...)` submits an asynchronous job and returns the job
record. `client.jobs.wait(id)` polls until the job ends.

```python
from velora import VeloraClient

with VeloraClient("http://127.0.0.1:8765") as client:
    client.models.load("piper-en-us-lessac-medium", device="cpu")

    job = client.speech.generate(
        text="Welcome to the world of VELORA.",
        model_id="piper-en-us-lessac-medium",
        language="en",
        pace=1.0,
    )
    result = client.jobs.wait(job["id"], timeout=300)

    if result["status"] != "completed":
        raise RuntimeError(result.get("error"))

    asset_id = result["result"]["id"]
    client.assets.download(asset_id, "welcome.wav")
```

Arguments of `generate`:

| Argument | Default | Notes |
| --- | --- | --- |
| `text` | required | Can contain cue tags such as `[pause 300ms]` |
| `voice_id` | `None` | Voice profile id from Voice Lab |
| `builtin_voice` | `None` | Built-in voice name (Maya only) |
| `language` | `"en"` | Language code the model supports |
| `model_id` | `None` | Default: loaded model, else first installed model |
| `emotion` | `"neutral"` | Only when the model supports emotion control |
| `intensity` | `0.7` | 0.0–1.0 |
| `instruction` | `None` | Delivery instruction; only when the model supports style instructions |
| `pace` | `1.0` | 0.5–2.0 |
| `seed` | `None` | Optional integer |

A control the selected model does not support raises `ApiError` with status 422
and code `capability_error`.

## Synchronous (OpenAI-compatible) call

```python
audio_bytes = client.speech.speak(
    input="Hello from VELORA.",
    model="piper-en-us-lessac-medium",
    response_format="wav",
)
open("hello.wav", "wb").write(audio_bytes)
```

`POST /v1/audio/speech` accepts `text` or `input`, `model_id` or `model`,
`voice_id` or `voice`, and `response_format` (`wav`, `mp3`, `flac`, `ogg`).
With `async_mode=True` it returns a job (HTTP 202) instead.

## Voices

```python
# Reference-only import (no cloning claim)
voice = client.voices.import_reference("clean_clip.wav", "My Narration", "en")

# Zero-shot cloned profile (needs a model that supports cloning)
cloned = client.voices.clone("clean_clip.wav", "My Clone", "en")

voices = client.voices.list()
job = client.voices.preview(voice["id"], text="This is a preview.")
client.jobs.wait(job["id"])
```

A voice object has `id`, `name`, `kind` (`reference`, `cloned`, `trained`),
`language`, `description`, `reference_duration`, `has_reference`,
`validation_status` (`verified` or `needs_review`), `validation_message`, and
`reference_path`.

## Errors

```python
from velora import ApiError, VeloraError

try:
    client.models.load("voxcpm2")
except ApiError as exc:
    print(exc.status, exc.code, exc.hint)
except VeloraError as exc:
    print(exc)          # e.g. server not reachable
```

- `VeloraError`: base error, also used when the server is unreachable or a wait
  times out.
- `ApiError`: HTTP error with `status`, `code`, `hint` and `payload`.
- `KeyError` or `TypeError` means the call was made with wrong arguments.

## Agent workflow

The same steps work for any local client or coding agent:

1. `client.health()` — check the server is running and if a key is needed.
2. `client.models.list()` — find installed models and their capabilities.
3. `client.models.load(id)` — load one (or let generation auto-load it).
4. `client.voices.list()` — choose a voice profile, if needed.
5. `client.speech.generate(...)` — submit a job.
6. `client.jobs.wait(job_id)` — wait for `completed`.
7. `client.assets.download(asset_id, path)` — get the WAV.

A cloud-hosted agent cannot reach your `127.0.0.1` directly. Use a local agent,
or expose the server only with an explicit, secured setup
(`VELORA_ALLOW_REMOTE_NETWORK=true`, auth mode `required`, and a reverse proxy).
