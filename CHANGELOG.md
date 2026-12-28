# Changelog

All notable changes to VELORA are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [0.1.0] — 2026-12-28

First working build. Verified on Windows 11 with Python 3.13.5 and Flutter 3.50.4.

### Added

- **Engine (`velora_core`)**
  - SQLite storage with migrations, per-category storage folders with overrides,
    ZIP backup and restore with a pre-restore safety copy.
  - Model manager with a catalog (Piper EN, Piper HI, VoxCPM2, Maya 2 Native),
    background downloads from Hugging Face with progress and cancel, one loaded
    model at a time, GPU/CUDA probing through `nvidia-smi`, and honest
    environment checks per adapter.
  - Adapters: Piper ONNX (verified on CPU), VoxCPM2 and Maya 2 Native
    (implemented, reported unavailable without their packages/weights).
  - Generation service: cue parser (`[pause 400ms]`, `[calm]`, `[breath]`,
    `[emphasis]`), emotion presets and delivery instruction builder, closed
    capability validation, EBU R128 mastering through FFmpeg, silence trimming,
    export to WAV/MP3/FLAC/OGG, waveform peaks, history.
  - Background job queue with progress, cancel, and event listeners.
  - Voice manager: reference import, zero-shot clone profiles, quality checks
    (duration, SNR, clipping), reference waveforms, preview jobs.
  - Dialogue Studio: projects, scenes, characters with voices, lines, single-line
    and batch generation, scene stitching/export.
  - Dubbing Studio: media import with FFmpeg probing and preview frame, audio
    extraction, transcription adapter (faster-whisper), speaker diarization
    adapter (pyannote), translation adapters (local LLM, Argos, manual),
    per-speaker voice mapping, per-segment synthesis with optional tempo
    auto-fit (0.75x–1.35x, pitch preserved), sync drift report, mix with ducked
    original audio, SRT/VTT subtitles, MP4 export with embedded subtitles.
  - Audio Workshop: import, waveform, metrics (LUFS, peak, RMS, clipping,
    silence gaps), trim, silence removal, fades, peak and loudness
    normalization, format/sample-rate/channel conversion, stitch, batch process.
  - Training manager: dataset validation, quality checks and JSONL manifest; the
    training run itself is gated and reports honestly that execution is not
    enabled in this build.
  - API key manager (PBKDF2-SHA256 hashes, keys shown once) with `auto`,
    `required` and `off` auth modes and a localhost bootstrap for `required`.
- **API (`velora_api`)**
  - FastAPI app on `127.0.0.1:8765` under `/v1`: health, status, gpu, settings,
    storage, backups, emotions, expression controls, models, voices, speech,
    jobs, assets, history, projects/scenes/lines, dubbing, workshop, keys, logs,
    developer info, training, WebSocket events.
  - OpenAI-compatible `POST /v1/audio/speech` (sync audio or `async_mode` job),
    structured error bodies, request logging with optional text redaction.
- **Integrations**
  - Python SDK (`velora`), CLI (`velora`), MCP stdio server (`velora-mcp`,
    12 tools).
- **Desktop app (`apps/desktop`, Flutter)**
  - Launch intro with real initialization steps, failure screen with retry and
    safe mode, shell with sidebar, top bar, telemetry, notifications, toasts.
  - Screens: Generate, Voice Lab, Expression Lab, Dialogue Studio, Dubbing
    Studio, Audio Workshop, Developer Hub, Settings.
- **Tests**
  - 30 pytest tests: API core, auth modes, voices, workshop, dialogue, dubbing,
    audio units, SDK/CLI/MCP against a live server, and real Piper generation
    (when the Piper voice files exist locally).
  - 2 Flutter tests for formatting helpers and widget rendering.
- **Docs**
  - README, architecture, installation, development, model guide, API, SDK, CLI,
    MCP, storage, troubleshooting, dubbing guide, release guide, progress log.

### Known limitations

- Windows `.exe` and installer were not built on the development machine because
  Visual Studio C++ Build Tools are not installed. `flutter analyze` and
  `flutter test` pass.
- VoxCPM2, Maya 2 Native, faster-whisper, pyannote, Argos and Demucs are not
  installed or verified on the development machine. Their adapters report
  unavailability instead of faking results.
- Fine-tuning execution is not enabled; datasets are validated and exported as
  JSONL manifests only.
- The desktop UI was checked with `flutter analyze`, `flutter test` and the API
  contract, but it was not clicked through on a live window in this environment.
