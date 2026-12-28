# VELORA Development Progress

Last updated: 2026-12-28 · Version 0.1.0

This file records what is implemented and what was actually tested. Only
measured facts are listed. "Implemented, not verified" means the code exists but
the required tool or model was not available on the development machine.

Development machine: Windows 11, Intel Core i5-14400F, NVIDIA RTX 3060 12 GB,
16 GB RAM, Python 3.13.5, Flutter 3.50.4, FFmpeg 6.1.1. Visual Studio C++ Build
Tools are not installed.

## Phase 0 — Repository and foundation: partial

- Done: repository connected to `https://github.com/CodeWithAN5H/VELORA`
  (remote `origin`), design inspected in `design/`, Python venv and Flutter SDK
  checked, dependency groups defined in `pyproject.toml`, license files written.
- Not done: public push to GitHub (awaiting user decision).
- Blocker: no Visual Studio C++ Build Tools → no Windows `.exe` build.

## Phase 1 — Core inference engine: working with Piper on CPU

- Done: engine package, adapter interface, model catalog, model manager
  (download with progress/cancel, verification, load/unload, GPU probe),
  background job queue with cancel and events, structured errors, FFmpeg audio
  pipeline, SQLite storage.
- Verified: Piper English model load and generation through the API and CLI
  (`tests/test_piper_generation.py`, `scripts/smoke_test.py`).
- Implemented, not verified: VoxCPM2 adapter, Maya 2 Native adapter. Packages
  and weights are not installed. Loading them reports `engine_unavailable` with
  a hint.
- Not verified: CUDA inference on any engine. `nvidia-smi` GPU probing exists.

## Phase 2 — Voice cloning: implemented, partially verified

- Done: reference import, quality check (duration, SNR, clipping, silence),
  voice profiles and extra references, waveform, preview job, delete, zero-shot
  clone profile (`POST /v1/voices/clone`).
- Verified: import, validation messages, metadata update, preview on Piper,
  delete. Clone profile creation is tested with Piper.
- Not verified: actual zero-shot cloning audio output (needs a cloning model
  such as VoxCPM2).

## Phase 3 — Expression engine: implemented, verified where supported

- Done: 9 emotion presets, intensity, delivery instructions, style presets,
  pace, pause and breath cues, emphasis cue, capability-based control list.
- Verified: cue parsing and pause-gap behavior (unit tests and real Piper
  measurement); capability rejection on Piper for emotion, instruction, cloning,
  emphasis. On Piper only pace and pause cues take effect, and the UI/API expose
  only those.
- Not verified: emotion and style effects with VoxCPM2 (not installed).

## Phase 4 — Desktop application: code complete, checks pass, not run on screen

- Done: launch intro with real backend checks and failure recovery, shell with
  sidebar and top bar, and 8 screens (Generate, Voice Lab, Expression Lab,
  Dialogue Studio, Dubbing Studio, Audio Workshop, Developer Hub, Settings), API
  client with WebSocket events, audio playback, theme and widgets from `design/`.
- Verified: `flutter analyze` → 0 errors and 0 warnings (42 info-level lints, mostly a Flutter 3.50 `material.dart` deprecation notice); `flutter test` → 2 passed.
- Not verified: live window run. No Windows build (missing C++ build tools).
- Known gap: UI was not clicked through against a running backend.

## Phase 5 — Dialogue Studio: working

- Done: projects, scenes, characters with voice assignment, lines, line
  generation, batch scene generation, scene stitch/export.
- Verified: API flow tests (`tests/test_dialogue_workshop_units.py`) with a real
  live server; generation calls are covered through the shared job pipeline.

## Phase 6 — Developer integration: working

- Done: REST API under `/v1` with OpenAPI, WebSocket `/v1/ws`, auth modes with
  PBKDF2 keys and bootstrap, Python SDK, CLI, MCP server (12 tools), request logs.
- Verified: 30 pytest tests pass, including live-server tests for SDK, CLI
  subprocess and MCP stdio, and auth mode tests.

## Phase 7 — Dubbing Studio: pipeline implemented, tool-dependent steps not verified

- Done: import and probe, preview frame, audio extraction, transcription job
  (faster-whisper adapter), diarization (pyannote adapter + single-speaker
  fallback), translation adapters (local LLM, Argos, identity/manual), manual
  segment editing, speaker-to-voice mapping, per-segment and batch generation
  with optional tempo fit (0.75x–1.35x, pitch kept), mix with lowered original,
  SRT/VTT subtitles with edit/save, MP4/audio export.
- Verified: import, extract, missing-tool errors, manual segments, voice
  assignment, export-before-generate error, subtitles, on WAV input
  (`tests/test_dubbing.py`).
- Not verified: real transcription, diarization, translation and video export;
  those tools are not installed and no video fixture was tested.
- Not implemented: stem separation (Demucs), lip sync.

## Phase 8 — Voice training: dataset tools only

- Done: requirements and machine check, dataset upload and validation, JSONL
  manifest export, start endpoint gated by model support and GPU memory.
- Not enabled: the training run itself. The endpoint says so unless the
  environment supports it; VoxCPM2 LoRA needs about 20 GB VRAM, above this GPU.

## Phase 9 — Optimization and release: partial

- Done: tests, smoke test, docs, license files, changelog, error handling review,
  backup/restore tests, storage override test, `.gitignore` review.
- Not done: Windows installer, release build, GitHub release, manual UI pass.

## Measured results

| Check | Result | Date |
| --- | --- | --- |
| `pytest -q` | 30 passed in 35.52 s | 2026-12-28 |
| `scripts/smoke_test.py --no-download` | Piper load 2.87 s; 2.935 s audio; 48 kHz WAV; RTF 0.31; −17.3 LUFS | 2026-12-29 (local time) |
| `flutter analyze` | 0 errors, 0 warnings, 42 info-level lints (exit code 1 because of the info lints) | 2026-12-28 |
| `flutter test` | 2 passed | 2026-12-28 |

## Environment inventory

Installed in `.venv`: fastapi 0.169.1, uvicorn 0.58.0, pydantic 2.14.4,
pydantic-settings 2.16.4, python-multipart 0.0.37, httpx 0.29.0, pytest 9.2.0,
pytest-asyncio 1.5.0, soundfile 0.14.0, numpy 2.5.5, piper-tts 1.9.2,
onnxruntime 1.32.0.

Not installed: faster-whisper, torch, voxcpm, pyannote.audio, argostranslate,
demucs, maya3.

Downloaded for local tests (ignored by git): Piper English Lessac medium
(~63 MB) in `.smoke-home/models/piper-en-us-lessac-medium`.

## Remaining tasks for a release

1. Install Visual Studio C++ Build Tools and run `flutter build windows --release`.
2. Do a manual desktop pass on a live window and fix any UI issues found.
3. Decide on push to GitHub and create the 0.1.0 tag and release.
4. Optional next engines: install `voxcpm` + torch and verify VoxCPM2 on the RTX
   3060; install faster-whisper and test dubbing transcription and video export.
5. Add an installer in `packaging/` that brings the Flutter build and the Python
   sidecar together.
