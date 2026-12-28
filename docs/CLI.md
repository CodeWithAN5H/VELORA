# CLI

The `velora` command talks to the local VELORA API. Start the server first with
`velora-api`, or use `velora serve`.

## Global options

```text
velora [--url URL] [--api-key KEY] [--json] <command> ...
```

| Option | Default | Meaning |
| --- | --- | --- |
| `--url` | `VELORA_API_URL` or `http://127.0.0.1:8765` | API address |
| `--api-key` | `VELORA_API_KEY` | API key |
| `--json` | off | Print JSON output |

Exit codes: `0` on success, `1` on an API or client error, `130` on Ctrl+C.
Errors go to stderr as JSON `{"error": {"code", "message", "hint", "details"}}`.

## Commands

### Serve

```bash
velora serve [--host 127.0.0.1] [--port 8765]
```

Starts the API server in this process. Same as `velora-api`.

### Status

```bash
velora status
velora --json status
```

Shows server version, auth status, loaded model and device, GPU and VRAM, voice
count, active jobs, FFmpeg availability and storage home.

### Models

```bash
velora models list
velora models status
velora models download piper-en-us-lessac-medium --wait
velora models load piper-en-us-lessac-medium --device auto
velora models unload
velora models delete piper-en-us-lessac-medium
```

`--device` is `auto`, `cpu` or `cuda`. `download --wait` prints progress to
stderr and exits 0 only when the model is installed.

### Voices

```bash
velora voices list
velora voices import clip.wav --name "My Voice" --language en
velora voices import clip.wav --name "My Voice" --clone
velora voices get <voice_id>
velora voices delete <voice_id>
velora voices preview <voice_id> --text "Hello." --output preview.wav
```

`voices import` creates a reference profile by default. Add `--clone` for a
zero-shot cloned profile (needs a model that supports cloning). `preview` needs a
loaded or installed model; use `--model <id>` to choose one and `--timeout` to
change the wait limit.

### Generate

```bash
velora generate --text "Hello world" --output hello.wav
velora generate --text "Hello world" --voice <voice_id> --language en --emotion neutral
velora generate --text "Hello" --model piper-en-us-lessac-medium --pace 1.1 --format mp3 -o hello.mp3
```

| Option | Default | Meaning |
| --- | --- | --- |
| `--text` | required | Text to speak (cue tags allowed) |
| `--voice` | none | Voice profile id |
| `--builtin-voice` | none | Built-in voice name (Maya only) |
| `--model` | loaded or first installed | Model id |
| `--language` | `en` | Language code |
| `--emotion` | `neutral` | Emotion preset |
| `--intensity` | `0.7` | 0.0–1.0 |
| `--instruction` | none | Delivery instruction |
| `--pace` | `1.0` | 0.5–2.0 |
| `--format` | `wav` | `wav`, `mp3`, `flac`, `ogg` |
| `--output`, `-o` | `velora_<asset>.wav` | Output file |
| `--no-wait` | off | Submit only and print the job |
| `--timeout` | `1800` | Seconds to wait |

`velora speak ...` is an alias for `velora generate ...`.

Example output:

```text
Saved hello.wav  (2.93s · 48000 Hz · RTF 0.31)
```

### Jobs

```bash
velora jobs list [--kind speech] [--state running]
velora jobs get <job_id>
velora jobs wait <job_id> [--timeout 1800]
velora jobs cancel <job_id>
```

### Projects (Dialogue Studio)

```bash
velora projects list
velora projects create "Episode 1" --kind dialogue
velora projects get <project_id>
velora projects delete <project_id>
```

### Dubbing

```bash
velora dubbing create clip.mp4 --target-language es --title "Clip"
velora dubbing list
velora dubbing get <dubbing_id>
```

Use the API or the desktop Dubbing Studio for the later steps (transcribe,
translate, assign voices, generate, export).

### Keys

```bash
velora keys list
velora keys create --name "My agent"
velora keys revoke <key_id>
```

The secret is shown only once in the `create` response, in the `key` field.

## Example: full API key setup

```bash
export VELORA_AUTH_MODE=required
velora serve &                              # required mode, no key exists yet
velora keys create --name "first-key"       # localhost bootstrap creates key 1
velora --api-key vlr_... keys create --name "agent key"
export VELORA_API_KEY=vlr_...
velora status
```

In `required` mode, a localhost client can create the first key only while no
active key exists. After that, every key call needs a valid key.
