# VELORA — Voice, Reimagined.

VELORA is a local-first AI voice and audio studio for Windows desktop. It has a
Flutter desktop app, an independent Python engine and REST API, a Python SDK, a
CLI and an MCP server for coding agents.

Everything runs on your machine. No account, no cloud service and no paid API
are needed for the core speech generation.

> Status: **0.1.0**. Verified end to end on Windows 11: Piper TTS on CPU,
> VoxCPM2 on the RTX 3060 (CUDA), faster-whisper transcription and the dubbing
> pipeline with MP4 export, and the Flutter Windows release build (starts and
> opens its window). Maya 2 Native (Linux only), pyannote diarization, Argos/
> local-LLM translation and Demucs are implemented as adapters but are **not
> installed or verified**. See [Known limitations](#known-limitations) and
> [PROGRESS.md](PROGRESS.md).

## What is in the box

| Part | Folder | What it does |
| --- | --- | --- |
| Engine | `core/velora_core` | Models, generation jobs, voices, dialogue, dubbing, audio processing, storage, API keys |
| API | `services/api/velora_api` | FastAPI server on `127.0.0.1:8765` under `/v1`, plus WebSocket and OpenAPI |
| Desktop app | `apps/desktop` | Flutter UI matching the design in `design/` |
| Python SDK | `sdk/python/velora` | `VeloraClient` over the local REST API |
| CLI | `apps/cli/velora_cli` | `velora` command: status, models, voices, generate, jobs, projects, dubbing, keys |
| MCP server | `integrations/mcp/velora_mcp` | `velora-mcp` stdio server with 12 tools |
| Tests | `tests` | pytest suite, including real Piper, faster-whisper and live-server tests |

## Requirements

- Windows 11 (primary target), Python 3.11 or newer (tested on 3.13.5).
- FFmpeg and FFprobe on `PATH` for audio processing, export and dubbing.
- Flutter 3.50 or newer (tested on 3.50.4) to build the desktop app.
- Optional: `piper-tts` for the verified CPU voice engine. Other engines need their
  own packages and weights; VELORA reports them as unavailable until you install them.

## Quick start (backend)

```bash
python -m venv .venv
source .venv/Scripts/activate      # Git Bash on Windows
pip install -e ".[piper,dev]"
velora-api                         # http://127.0.0.1:8765
```

Open <http://127.0.0.1:8765/docs> for the interactive API documentation.

Download the default Piper English voice, then generate speech:

```bash
velora models download piper-en-us-lessac-medium --wait
velora models load piper-en-us-lessac-medium
velora generate --text "Welcome to the world of VELORA." --output welcome.wav
```

Run the full local check:

```bash
python scripts/smoke_test.py        # downloads the voice if missing, then generates
./.venv/Scripts/python -m pytest -q
```

## Quick start (desktop app)

```bash
cd apps/desktop
flutter pub get
flutter run -d windows              # needs Visual Studio C++ Build Tools
```

If the API server is not running, start it with `velora-api`. The app connects to
`http://127.0.0.1:8765` by default. Set `VELORA_API_URL` to change it.

On the development machine the Visual Studio Build Tools 2022 (17.14.47) were
installed and `flutter build windows --release` succeeded (635.5 s). The
release build starts, opens its window and connects to the API. The final release
build was checked screen by screen on a live window (all 8 screens and their
tabs opened; Generate Speech, Expression Lab A/B and the Dubbing Studio generate
flow with VoxCPM2 worked), and it started from a fresh copy of the Release
folder with a fresh empty home. The Release folder also contains the Visual C++
runtime DLLs (`MSVCP140.dll`, `VCRUNTIME140.dll`, `VCRUNTIME140_1.dll`); the
`packaging/collect-windows.ps1` script copies them with the app. A real clean
Windows 11 test still needs to be done.
`flutter analyze` reports 0 errors
and 0 warnings (42 info-level lints, so it exits with code 1), and `flutter
test` passes 2 tests. See [docs/RELEASE.md](docs/RELEASE.md).

## Main modules

- **Generate** — text to speech with model, voice, language, emotion, pace,
  pauses and history.
- **Voice Lab** — import reference audio, check quality, create cloned voice
  profiles, preview and organize voices.
- **Expression Lab** — emotion presets, intensity, delivery instruction, pace
  and A/B comparison. Controls appear only when the model supports them.
- **Dialogue Studio** — projects, scenes, characters, voice assignment, line
  generation and batch generation, scene export.
- **Dubbing Studio** — import video or audio, extract audio, transcribe,
  diarize, translate, map voices, synthesize segments, fit timing, mix, make
  subtitles and export. Each step reports honestly when its tool is missing.
- **Audio Workshop** — import, trim, remove silence, normalize, convert,
  stitch and batch process.
- **Developer Hub** — server status, API keys, request logs, jobs and SDK/CLI/MCP
  setup.
- **Settings** — preferences, storage locations, backups, auth mode and about.

## Known limitations

- No Windows installer yet. The desktop release build was opened from a fresh
  copy with a fresh empty home; all 8 screens and tabs were opened and checked
  on the live window, and the Dubbing Studio generate flow with VoxCPM2 worked.
  Form actions on Dialogue Studio, Audio Workshop, Voice Lab import, model
  download, backup/restore, API key actions, dubbing export and audio playback
  were not clicked in the UI. A real clean Windows 11 machine was not available;
  the three Visual C++ runtime DLLs now ship next to `velora_desktop.exe`.
- Piper engines: `piper-en-us-lessac-medium` is verified end to end.
  `piper-hi-in-pratham-medium` is in the catalog and has the same code path, but
  was not downloaded or tested.
- VoxCPM2 is installed and verified on the RTX 3060: load, basic speech, emotion
  and style controls, zero-shot cloning and unload. Speed is modest (RTF about
  2.7–7.3 on this machine). Maya 2 Native is not supported on Windows.
- faster-whisper (`small` model) is installed and verified. pyannote.audio is not
  installed, so diarization falls back to one speaker; Argos Translate and the
  local LLM translator were not tested (translation was manual in the test);
  Demucs is not installed.
- Fine-tuning: dataset validation and JSONL manifest export work; the training
  run itself is not enabled.
- Lip sync is not part of the dubbing pipeline. TTS output does not change lip
  movement.

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- [docs/INSTALLATION.md](docs/INSTALLATION.md)
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)
- [docs/MODEL_GUIDE.md](docs/MODEL_GUIDE.md)
- [docs/API.md](docs/API.md)
- [docs/PYTHON_SDK.md](docs/PYTHON_SDK.md)
- [docs/CLI.md](docs/CLI.md)
- [docs/MCP.md](docs/MCP.md)
- [docs/STORAGE.md](docs/STORAGE.md)
- [docs/DUBBING_GUIDE.md](docs/DUBBING_GUIDE.md)
- [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)
- [docs/RELEASE.md](docs/RELEASE.md)
- [PROGRESS.md](PROGRESS.md) — phase log with measured results
- [CHANGELOG.md](CHANGELOG.md)

## Licensing and privacy

- Code: Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
- Dependencies: [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
- Models: [MODEL_LICENSES.md](MODEL_LICENSES.md). Weights are never bundled or
  committed. You download them from the upstream publisher.
- VELORA sends no recordings, generated audio or usage data anywhere. The API
  binds to `127.0.0.1` by default.

Only clone voices you own or have permission to use. Do not use VELORA for
deceptive impersonation, fraud or unauthorized identity simulation.
