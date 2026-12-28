# Installation

These steps were used on the development machine: Windows 11, Python 3.13.5,
Flutter 3.50.4, FFmpeg 6.1.1.

## 1. Python engine

```bash
python -m venv .venv
source .venv/Scripts/activate
pip install -e .
```

To add the Piper CPU voice engine and the test tools:

```bash
pip install -e ".[piper,dev]"
```

Optional extra groups (not verified in this build):

```bash
pip install -e ".[voxcpm]"     # VoxCPM2 + torch, needs CUDA 12+
pip install -e ".[whisper]"    # faster-whisper for dubbing transcription
```

This installs three commands: `velora-api`, `velora` and `velora-mcp`.

## 2. FFmpeg

FFmpeg and FFprobe must be on `PATH`. To use other locations, set
`VELORA_FFMPEG` and `VELORA_FFPROBE` (or `VELORA_FFMPEG_BIN` and
`VELORA_FFPROBE_BIN`). Check with:

```bash
ffmpeg -version
velora-api      # then: GET http://127.0.0.1:8765/v1/status -> "ffmpeg_available": true
```

## 3. Model weights

Weights are not shipped. Download them from VELORA or from the upstream source:

```bash
velora models list
velora models download piper-en-us-lessac-medium --wait
velora models load piper-en-us-lessac-medium
```

The download goes to `%LOCALAPPDATA%\VELORA\models\<model-id>` by default. To use
another folder, set `VELORA_HOME` before first start, or change the `models`
storage category in Settings. See [MODEL_GUIDE.md](MODEL_GUIDE.md).

## 4. Run the API server

```bash
velora-api
```

- URL: <http://127.0.0.1:8765>
- Docs: <http://127.0.0.1:8765/docs>
- OpenAPI JSON: <http://127.0.0.1:8765/openapi.json>
- WebSocket events: `ws://127.0.0.1:8765/v1/ws`

Useful environment variables:

| Variable | Default | Purpose |
| --- | --- | --- |
| `VELORA_HOME` | `%LOCALAPPDATA%\VELORA` | Storage root |
| `VELORA_HOST` | `127.0.0.1` | Bind address |
| `VELORA_PORT` | `8765` | Port |
| `VELORA_AUTH_MODE` | `auto` | `auto`, `required` or `off` |
| `VELORA_ALLOW_REMOTE_NETWORK` | `false` | Must be `true` before a non-local bind |
| `VELORA_LOG_LEVEL` | `INFO` | Log level |
| `VELORA_MAX_QUEUE_SIZE` | `4` | Max queued jobs |
| `VELORA_FFMPEG` / `VELORA_FFPROBE` | `ffmpeg` / `ffprobe` | Tool paths |

## 5. Desktop app (Flutter)

Requirements: Flutter 3.50+, and on Windows the Visual Studio C++ Build Tools
with the "Desktop development with C++" workload.

```bash
cd apps/desktop
flutter pub get
flutter run -d windows
```

Build a release folder:

```bash
flutter build windows --release
# output: apps/desktop/build/windows/x64/runner/Release/
```

The app expects the API at `http://127.0.0.1:8765`. Set `VELORA_API_URL` to use
another address. Start `velora-api` first, or use the start control in Developer
Hub if the server command is found.

> On the development machine the Flutter Windows build could not run because
> Visual Studio C++ Build Tools were missing. `flutter analyze` and
> `flutter test` passed. Treat the `flutter build windows` command as unverified
> until you run it on a machine with the build tools.

## 6. Verify the install

```bash
python scripts/smoke_test.py
./.venv/Scripts/python -m pytest -q
```

If the Piper voice is already in `.smoke-home`, add `--no-download` to the smoke
test. Expected result of the test suite: 30 passed. Tests that need Piper weights
are skipped when the weights are missing.

## First steps after install

1. Open <http://127.0.0.1:8765/docs> or the desktop app.
2. Open **Developer Hub** and confirm the server status is green.
3. Open **Settings → Models** and download a voice.
4. Open **Generate**, pick the model, type text and press Generate.
