# VELORA Development Progress

Last updated: 2026-12-29 · Version 0.1.0

This file records what is implemented and what was actually tested. Only
measured facts are listed. "Implemented, not verified" means the code exists but
the required tool or model was not available on the development machine.

Development machine: Windows 11, Intel Core i5-14400F, NVIDIA RTX 3060 12 GB,
16 GB RAM, Python 3.13.5, Flutter 3.50.4, FFmpeg 6.1.1. Visual Studio Build
Tools 2022 (17.14.47) are installed at `D:\VS2022BuildTools`.

All caches, weights and scripts used for local checks live in `.local/` on the
workspace drive (ignored by git): `.local/hf` (Hugging Face cache),
`.local/vox-home` (VoxCPM2), `.local/dub-home`, `.local/tmp`, `.local/pip-cache`.

## Phase 0 — Repository and foundation: done

- Done: repository connected to `https://github.com/CodeWithAN5H/VELORA`
  (remote `origin`), design inspected in `design/`, Python venv and Flutter SDK
  checked, dependency groups defined in `pyproject.toml`, license files written.
- Done: commit `1d99743` pushed to `origin/main`; remote `refs/heads/main`
  matched local HEAD.
- Done: Visual Studio Build Tools 2022 installed to `D:\VS2022BuildTools`.

## Phase 1 — Core inference engine: working with Piper and VoxCPM2

- Done: engine package, adapter interface, model catalog, model manager
  (download with progress/cancel, verification, load/unload, GPU probe),
  background job queue with cancel and events, structured errors, FFmpeg audio
  pipeline, SQLite storage.
- Verified: Piper English model load and generation through the API and CLI
  (`tests/test_piper_generation.py`, `scripts/smoke_test.py`).
- Verified: VoxCPM2 on the RTX 3060 through the engine API (see Measured
  results and `docs/MODEL_GUIDE.md`). Installed: `voxcpm` 2.0.3,
  `torch` 2.9.1+cu128, `torchaudio` 2.9.1+cu128. Weights 4.62 GB downloaded
  through the model manager.
- Fixed on the way: `core/velora_core/model_adapters/voxcpm.py` now loads
  `model.safetensors` with the safetensors `pread` backend and calls the model
  with `optimize=False`. The default mmap load crashed with an access violation
  on Windows with torch 2.9.1 + safetensors 0.8.0.
- Implemented, not verified: Maya 2 Native adapter (Linux only, not available on
  Windows).

## Phase 2 — Voice cloning: verified with VoxCPM2

- Done: reference import, quality check (duration, SNR, clipping, silence),
  voice profiles and extra references, waveform, preview job, delete, zero-shot
  clone profile (`POST /v1/voices/clone`).
- Verified: import, validation messages, metadata update, preview on Piper,
  delete, clone profile creation.
- Verified: real zero-shot cloning output with VoxCPM2 on CUDA: 18.28 s for
  2.771 s of 48 kHz audio (RTF 6.55) from an 8.17 s reference.

## Phase 3 — Expression engine: verified where supported

- Done: 9 emotion presets, intensity, delivery instructions, style presets,
  pace, pause and breath cues, emphasis cue, capability-based control list.
- Verified: cue parsing and pause-gap behavior (unit tests and real Piper
  measurement); capability rejection on Piper for emotion, instruction, cloning,
  emphasis. On Piper only pace and pause cues take effect, and the UI/API expose
  only those.
- Verified: emotion + instruction with VoxCPM2 (`happy`, intensity 0.8,
  instruction, pace 1.05) completed in 7.21 s for 2.657 s of 48 kHz audio. The
  audio was not judged by ear; only time, rate, loudness and duration were
  measured.

## Phase 4 — Desktop application: release build works, screens checked on a live window

- Done: launch intro with real backend checks and failure recovery, shell with
  sidebar and top bar, and 8 screens (Generate, Voice Lab, Expression Lab,
  Dialogue Studio, Dubbing Studio, Audio Workshop, Developer Hub, Settings), API
  client with WebSocket events, audio playback, theme and widgets from `design/`.
- Verified: `flutter analyze` → 0 errors and 0 warnings (42 info-level lints,
  mostly a Flutter 3.50 `material.dart` deprecation notice); `flutter test` → 2
  passed.
- Verified: `flutter build windows --release` → exit 0 (635.5 s first build,
  later 31–46 s incremental), `apps/desktop/build/windows/x64/runner/Release/velora_desktop.exe`
  (Release folder about 32 MB, plugin DLLs and `data/` present).
- Verified: launch check with `velora-api` on `127.0.0.1:8765` and home
  `.local/launch-home`: process alive, responding, window title `velora_desktop`,
  main window handle created, working set 123.5 MB, API health `ok`, closed
  cleanly.
- Verified on the final release build (screenshots and clicks on the live
  window): intro → Generate; all 8 screens open from the sidebar; Generate
  Speech with Piper produced Take 01 (8.66 s, 48 kHz, −16.8 LUFS, waveform and
  history updated); Expression Lab A/B comparison produced both takes on Piper;
  Developer Hub tabs (API Keys, Request Logs, SDK·CLI·MCP, Server & Stats) and
  all Settings tabs (General, Appearance, Models, Generation, Storage & Backup,
  Privacy, About) render with live data.
- Verified (simulated clean launch): the Release folder copied to a new folder
  `.local/clean-machine-4/VELORA`, a fresh empty home `.local/ui-home3` (Piper
  files only), API on a separate port 8766 with a fresh home. The app opened the
  shell by itself, connected, loaded Piper and generated speech.
- Not done: a true clean Windows machine/VM. Windows Sandbox and WSL are not
  installed here. The exe imports `MSVCP140.dll`, `VCRUNTIME140.dll` and
  `VCRUNTIME140_1.dll` (Visual C++ 2015–2022 runtime). Those three DLLs now sit
  next to `velora_desktop.exe` in the Release folder (unmodified copies from
  `D:\VS2022BuildTools\VC\Redist\MSVC\14.44.35112\x64\Microsoft.VC143.CRT`,
  valid Microsoft signatures; the Visual Studio 2022 license terms allow
  redistributing unmodified files from `VC\redist`). `packaging/collect-windows.ps1`
  copies the Release folder and the DLLs into `dist\VELORA-windows-x64`. The
  clean-machine check still runs on the development machine and does not prove
  a fresh Windows install.
- Fixed during this pass:
  - Launch intro stuck when backend init finished after the 2.1 s minimum
    (`launch_intro.dart` never called `_maybeEnter` again once `booted` was set).
  - Generate Speech sent the default emotion `calm` to Piper, which the backend
    rejects (`capability_not_supported`). Piper has no emotion control; the UI
    now sends `neutral` and shows Neutral on locked emotion controls. Same fix
    for Expression Lab Take B.
  - Settings General read wrong status keys, showing GPU memory `-- MB` and
    `CUDA runtime Not available (CPU mode only)`; now shows 12288 MB and
    `Available (CUDA 12.8 · torch 2.9.1+cu128)`.
  - Developer Hub `Home directory` always showed `--`; fixed.
  - `velora-api --host/--port` did not pass the real bind address to the app
    settings, so Developer Hub listed `http://127.0.0.1:8765` when the server ran
    on another port; fixed in `velora_api/__main__.py`.
  - Voice Lab filter tabs wrapped and clipped (`Refere nce`); segmented tab
    labels now stay on one line.
- Verified on the live release build: Dubbing Studio full generate flow with
  VoxCPM2 as the generation model. Engine set to VoxCPM2 (OpenBMB) in Generate,
  New Import of `sample.mp4` (target English), Transcribe (3 segments),
  "Dubbing Test Voice" assigned to Speaker 1, Translate Dialogue with provider
  Manual, then Generate All Segments. The job ran with `model_id: voxcpm2`,
  VoxCPM2 loaded on CUDA, 3 of 3 segments generated, `voice_applied: true` on
  all three; drift −0.495 s, −0.239 s, −0.081 s (auto-fit off); status showed
  `Dubbed`, top bar `Ready · VoxCPM2`, segment player and timeline clips
  appeared (segment 1 flagged `−0.49 s short`). MP4 export from the UI and
  audio playback were not clicked.
- Not exercised in the UI: form actions on Dialogue Studio, Audio Workshop,
  Voice Lab import, model download/load buttons, backup/restore, API key
  actions, audio playback, update check. Dubbing export is recorded below
  (2026-12-30).
## Phase 5 — Dialogue Studio: working

- Done: projects, scenes, characters with voice assignment, lines, line
  generation, batch scene generation, scene stitch/export.
- Verified: API flow tests (`tests/test_dialogue_workshop_units.py`) with a real
  live server; generation calls are covered through the shared job pipeline.

## Phase 6 — Developer integration: working

- Done: REST API under `/v1` with OpenAPI, WebSocket `/v1/ws`, auth modes with
  PBKDF2 keys and bootstrap, Python SDK, CLI, MCP server (12 tools), request logs.
- Verified: pytest suite passes, including live-server tests for SDK, CLI
  subprocess and MCP stdio, and auth mode tests.

## Phase 7 — Dubbing Studio: pipeline verified end to end with faster-whisper + Piper

- Done: import and probe, preview frame, audio extraction, transcription job
  (faster-whisper adapter), diarization (pyannote adapter + single-speaker
  fallback), translation adapters (local LLM, Argos, identity/manual), manual
  segment editing, speaker-to-voice mapping, per-segment and batch generation
  with optional tempo fit (0.75x–1.35x, pitch kept), mix with lowered original,
  SRT/VTT subtitles with edit/save, MP4/audio export.
- Verified with unit/API tests (`tests/test_dubbing.py`, 5 passed;
  `tests/test_piper_generation.py`, 6 passed): import, extract, preview path,
  missing-tool errors, manual segments, voice assignment, export-before-generate
  error, subtitles, non-cloning dubbing generation with default voice.
- Verified by hand on a real 8.17 s MP4 (640×360, h264 + AAC, one English
  speaker; fixture in `.local/dubbing-fixture`): see Measured results.
- Fixed on the way:
  - dubbing source/preview paths used `projects/<id>/...` instead of
    `projects/dubbing/<id>/...`;
  - faster-whisper now gets float32 audio from the extracted WAV instead of a
    path (newer PyAV raised `TypeError: open() got an unexpected keyword
    argument 'metadata_errors'`);
  - `PyannoteDiarizer.available()` no longer crashes when `pyannote` is absent;
  - non-cloning models (Piper) generate dubbing segments with their default
    voice and record `voice_applied: false` and `voice_note` in the segment
    timing meta;
  - video exports register as assets through FFprobe instead of WAV decoding.
- Verified by hand with VoxCPM2 as the generation model on the same 8.17 s
  MP4: load 134.8 s, transcription 28.9 s, generation 66.9 s for 3 segments
  (drift −0.228 / −0.367 / −0.044 s, `voice_applied: true`), mix 0.75 s, export
  1.25 s → 380,586-byte MP4, 8.08 s. Cloned voice similarity was not judged by
  ear.
- Not verified: pyannote diarization (not installed), Argos and local LLM
  translation (not tested; translation was manual).
- Not implemented: stem separation (Demucs), lip sync.
- Fixed on 2026-12-30 (the retry-on-abrupt-end fix was reverted; the sample
  voice reference was the cause of the poor dub, not the app):
  - segments with no voice profile failed on VoxCPM2 with a validation error;
    they now use the model's default voice (`voice_applied: false`, default-
    voice `voice_note`); the desktop voice list has `Model default voice` and
    `assign-voice` accepts `voice_id: null`;
  - mix and export now accept `original_gain_db: null` (dub only). Dubbing
    Studio has a `Keep original audio` switch, off by default, and the export
    sends `null` when it is off. The earlier export kept the original audio at
    −12 dB under the dub, which left the original voice audible under the new
    one.
- Verified from the desktop release build on 2026-12-30: Dubbing Studio job
  with VoxCPM2 and `Model default voice` (no voice reference), Generate All
  Segments → 3 of 3 `Dubbed`, generated drift +0.08 / +0.011 / +0.12 s
  (`on_sync: true`), then Export MP4 with `Keep original audio` off → Save As
  wrote `sample_dub_en.mp4`. Check of the file (not by ear): 8.16 s, h264 +
  AAC 48 kHz mono, 353,009 bytes; exported audio RMS −20.8 dBFS; correlation
  with the source audio 0.030 (original voice not in the mix); faster-whisper
  returns all three lines. Audio quality was not judged by ear.

## Known issues (open)

- Dubbing voice cuts off at the end (reported 2026-12-30, not fixed): the user
  reported that the last moments of a voice line are cut before the line is
  complete. Not reproduced or measured yet. Possible causes are the generated
  clip length, silence trimming, or the segment timing limit.

## Phase 8 — Voice training: dataset tools only

- Done: requirements and machine check, dataset upload and validation, JSONL
  manifest export, start endpoint gated by model support and GPU memory.
- Not enabled: the training run itself. The endpoint says so unless the
  environment supports it; VoxCPM2 LoRA needs about 20 GB VRAM, above this GPU.

## Phase 9 — Optimization and release: partial

- Done: tests, smoke test, docs, license files, changelog, error handling review,
  backup/restore tests, storage override test, `.gitignore` review (`.local/`
  added).
- Not done: Windows installer, GitHub release/tag, manual screen-by-screen UI
  pass.

## Measured results

| Check | Result | Date |
| --- | --- | --- |
| `flutter build windows --release` | exit 0 in 635.5 s; Release folder 32 MB | 2026-12-29 |
| Desktop launch check | responding window `velora_desktop`, working set 123.5 MB, API `ok`, closed cleanly | 2026-12-29 |
| VoxCPM2 download | 9 files, 4,960,734,425 bytes (4.62 GB) in 387.5 s | 2026-12-29 |
| VoxCPM2 load (RTX 3060, CUDA, bfloat16) | 104.27 s; 4.95 GB torch-allocated VRAM | 2026-12-29 |
| VoxCPM2 basic speech | 29.88 s for 4.085 s audio (48 kHz), RTF 7.28, −16.7 LUFS (first call) | 2026-12-29 |
| VoxCPM2 emotion + instruction | 7.21 s for 2.657 s audio, RTF 2.68, −17.8 LUFS | 2026-12-29 |
| VoxCPM2 zero-shot cloning | 18.28 s for 2.771 s audio, RTF 6.55 | 2026-12-29 |
| VoxCPM2 unload | 0.49 s; torch memory 0.01 GB | 2026-12-29 |
| Dubbing e2e MP4: import / extract / preview | 4.35 s / 2.26 s / 25,198 bytes | 2026-12-29 |
| Dubbing e2e: transcribe (faster-whisper `small`) | 29.9 s; 3 segments; language `en`, prob 1.0 | 2026-12-29 |
| Dubbing e2e: diarize | 1.98 s; single-speaker fallback | 2026-12-29 |
| Dubbing e2e: generate (Piper, 3 segments) | 47.87 s; drift +0.346 / −0.456 / +0.023 s; `voice_applied: false` | 2026-12-29 |
| Dubbing e2e: mix / subtitles / export | 3.33 s / 246 chars / 7.31 s → 371,111 bytes, 8.08 s MP4 (h264 + AAC 48 kHz mono + mov_text) | 2026-12-29 |
| Dubbing e2e with VoxCPM2: load / transcribe / generate | 134.8 s / 28.9 s / 66.9 s (3 segments; drift −0.228 / −0.367 / −0.044 s; `voice_applied: true`) | 2026-12-29 |
| Dubbing e2e with VoxCPM2: mix / export | 0.75 s / 1.25 s → 380,586 bytes, 8.08 s MP4 (h264 + AAC 48 kHz mono + mov_text); total 250.8 s | 2026-12-29 |
| Dubbing Studio UI, VoxCPM2 default voice: Generate All → Export MP4 (dub only) | 3 of 3 `Dubbed`; drift +0.08 / +0.011 / +0.12 s; 353,009 bytes, 8.16 s MP4 (h264 + AAC 48 kHz mono); export vs source correlation 0.030; transcript returns all three lines | 2026-12-30 |
| `pytest -q` | 32 passed in 118.40 s; after the later desktop/API fixes 32 passed in 32.68 s | 2026-12-29 |
| `scripts/smoke_test.py --no-download` | Piper load 2.87 s; 2.935 s audio; 48 kHz WAV; RTF 0.31; −17.3 LUFS | 2026-12-29 (local time) |
| `flutter analyze` | 0 errors, 0 warnings, 42 info-level lints (exit code 1 because of the info lints) | 2026-12-28 |
| `flutter test` | 2 passed | 2026-12-28 |

## Environment inventory

Installed in `.venv`: fastapi 0.169.1, uvicorn 0.58.0, pydantic 2.14.4,
pydantic-settings 2.16.4, python-multipart 0.0.37, httpx 0.29.0, pytest 9.2.0,
pytest-asyncio 1.5.0, soundfile 0.14.0, numpy 2.5.5, piper-tts 1.9.2,
onnxruntime 1.32.0, faster-whisper 1.2.1, torch 2.9.1+cu128, torchaudio
2.9.1+cu128, voxcpm 2.0.3 (plus funasr 1.5.0, transformers 5.27.1, modelscope
1.40.3, gradio 6.34.0, torchcodec 1.0.0).

Not installed: pyannote.audio, argostranslate, demucs, maya3.

Downloaded for local tests (ignored by git): Piper English Lessac medium
(~63 MB) in `.smoke-home/models/piper-en-us-lessac-medium`; faster-whisper
`small` in `.local/hf`; VoxCPM2 (4.62 GB) in `.local/vox-home/models/voxcpm2`.

## Remaining tasks for a release

1. Start the release build on a real clean Windows 11 machine (with the API
   sidecar) before publishing. The VC++ runtime DLLs now travel with the app.
2. Click through the remaining UI actions listed in Phase 4 (dialogue, dubbing
   export and playback, workshop, Voice Lab import, model download, backup/
   restore, API keys) and fix anything found.
3. Add an installer in `packaging/` that brings the Flutter build and the
   Python sidecar together (the VC++ DLLs are collected by
   `packaging/collect-windows.ps1`; an installer can run `VC_redist.x64.exe`).
4. Optional next tools: pyannote diarization and Argos/local LLM translation with
   real tests.
5. Create the 0.1.0 tag and GitHub release when ready.
