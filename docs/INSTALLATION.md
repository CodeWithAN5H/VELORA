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

Optional extra groups (both verified on the dev machine):

```bash
pip install -e ".[voxcpm]"     # VoxCPM2 + torch, needs CUDA 12+
pip install -e ".[whisper]"    # faster-whisper for dubbing transcription
```

For VoxCPM2 on NVIDIA, install a CUDA build of PyTorch first so the extra does not
pull a CPU-only wheel (the dev machine used `torch==2.9.1+cu128` and
`torchaudio==2.9.1+cu128` from the PyTorch cu128 index, then `pip install voxcpm`
with a constraints file pinning both). See [MODEL_GUIDE.md](MODEL_GUIDE.md).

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

> On the development machine the Visual Studio Build Tools 2022 (17.14.47) were
> installed and `flutter build windows --release` succeeded in 635.5 s. The
> Release folder is about 32 MB; it contains `velora_desktop.exe`, the Flutter
> DLL, the plugin DLLs and the `data` folder. The build was started with the API
> on `127.0.0.1:8765` and stayed responsive with a window titled `velora_desktop`
> (working set 123.5 MB) before it closed cleanly. The screens were not clicked
> through.

## 6. Verify the install

```bash
python scripts/smoke_test.py
./.venv/Scripts/python -m pytest -q
```

If the Piper voice is already in `.smoke-home`, add `--no-download` to the smoke
test. Tests that need Piper weights are skipped when the weights are missing (see
`PROGRESS.md` for the latest test count).

## First steps after install

1. Open <http://127.0.0.1:8765/docs> or the desktop app.
2. Open **Developer Hub** and confirm the server status is green.
3. Open **Settings → Models** and download a voice.
4. Open **Generate**, pick the model, type text and press Generate.
