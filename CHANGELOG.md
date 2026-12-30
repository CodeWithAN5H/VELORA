# Changelog

All notable changes to VELORA are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased] — 2026-12-29

### Added

- Dubbing Studio: `Keep original audio` switch on the segment inspector (off by
  default) and `Model default voice` in the speaker voice list. With the switch
  off, the export sends `original_gain_db: null` and the MP4 audio is the dubbed
  dialogue only; on it, the original audio is mixed under the dub at the chosen
  level. The export dialog says which mode is active and the timeline shows
  `original audio · muted` when it is off.
- Windows release build: Visual Studio Build Tools 2022 (17.14.47) installed at
  `D:\VS2022BuildTools`; `flutter build windows --release` succeeds (635.5 s)
  and the `velora_desktop.exe` release build starts with a responsive window.
- VoxCPM2 verified on the RTX 3060 (CUDA, bfloat16) through the engine API:
  load 104.3 s, about 4.95 GB torch-allocated VRAM, basic speech, emotion and
  style instruction, zero-shot cloning and unload.
- faster-whisper 1.2.1 verified with dubbing transcription (`small` model).
- Dubbing pipeline verified end to end on a real MP4: import, extract, preview,
  transcribe, generate with Piper, mix, subtitles and MP4 export (h264 + AAC
  48 kHz mono + mov_text subtitle track).
- Windows release folder now includes the Visual C++ runtime DLLs
  (`MSVCP140.dll`, `VCRUNTIME140.dll`, `VCRUNTIME140_1.dll`) next to
  `velora_desktop.exe`, copied unmodified from Visual Studio Build Tools
  `VC\Redist\MSVC\14.44.35112\x64\Microsoft.VC143.CRT` as the Visual Studio
  license terms allow. New script `packaging/collect-windows.ps1` collects the
  Release folder and these DLLs into `dist/VELORA-windows-x64`.
- Dubbing Studio generate flow checked on the live release build with VoxCPM2
  as the generation model: import, transcribe, voice assign, manual translate
  and Generate All Segments (3 of 3 segments, voice applied).

### Fixed

- Dubbing generation with VoxCPM2 (and other zero-shot cloning models) failed
  with a validation error when a segment had no voice profile. A segment with no
  `voice_id` now uses the model's default voice and records `voice_applied:
  false` and the default-voice `voice_note` (`assign-voice` accepts `voice_id:
  null` to clear a profile).
- Dubbing export mixed the original audio at −12 dB by default, so the original
  voice stayed audible under the dubbed voice and sounded like two voices. The
  mix and export now accept `original_gain_db: null` (no original audio), and
  the desktop export uses it unless `Keep original audio` is on.
- Dubbing extraction and preview resolved `projects/<id>/...` instead of
  `projects/dubbing/<id>/...`, so extract, preview, mix and export failed.
- faster-whisper transcription passed the file path to newer PyAV, which raised
  `TypeError: open() got an unexpected keyword argument 'metadata_errors'`.
  The adapter now decodes the extracted WAV and passes float32 samples.
- `PyannoteDiarizer.available()` raised `ModuleNotFoundError` when pyannote was
  absent; diarization in `auto` mode now falls back to one speaker.
- Dubbing generation with a non-cloning model (Piper) failed with a capability
  error even when a voice was assigned. It now uses the model's default voice
  and records `voice_applied: false` and a `voice_note` in the segment timing.
- Video exports failed asset registration because the file was decoded as WAV.
  Video files are now probed with FFprobe and registered with video media
  types.
- VoxCPM2 load crashed with an access violation on Windows with torch 2.9.1 +
  safetensors 0.8.0. The adapter now loads with the safetensors `pread` backend
  and calls the model with `optimize=False`.

### Fixed (desktop UI pass, 2026-12-29)

- Launch intro no longer stays on the splash screen when backend initialization
  finishes after the 2.1 s minimum; it now enters the shell as soon as the app
  is ready.
- Generate Speech no longer fails on models without emotion control (Piper) when
  the saved default emotion is not neutral. The UI sends `neutral` and shows
  Neutral on locked emotion controls; the same applies to Expression Lab Take B.
- Settings → General shows real GPU memory and CUDA state (it read wrong status
  keys and showed `-- MB` / "Not available").
- Developer Hub shows the Home directory and the real API port; `velora-api
  --host/--port` now passes the bind address into the app settings.
- Voice Lab filter tabs stay on one line instead of wrapping and clipping.
- Docs record the live screen-by-screen UI pass, the simulated clean launch, and
  the remaining need for a real clean Windows 11 test and the Visual C++ runtime.

### Known issues

- Dubbing voice cuts off at the end: the user reported that the last moments of
  a voice line are cut before the line is complete. Not reproduced or measured
  yet, and not fixed. Possible causes are the generated clip length, silence
  trimming, or the segment timing limit.

### Changed

- `.gitignore` ignores the local `.local/` working folder.
- Tests: 32 pytest tests pass (118.4 s); `test_dubbing.py` covers
  extract/preview paths and the missing-engine path; `test_piper_generation.py`
  covers dubbing generation with the default voice.
- Docs updated with the measured results and the remaining gaps.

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

- At first build: no Windows `.exe` and no installer because Visual Studio C++
  Build Tools were not installed. `flutter analyze` and `flutter test` pass.
  (The release build was made in the Unreleased section above; the installer is
  still missing.)
- At first build: VoxCPM2, Maya 2 Native, faster-whisper, pyannote, Argos and
  Demucs were not installed or verified on the development machine. Their
  adapters report unavailability instead of faking results. (VoxCPM2 and
  faster-whisper are verified in the Unreleased section above; Maya, pyannote,
  Argos and Demucs are still not installed.)
- Fine-tuning execution is not enabled; datasets are validated and exported as
  JSONL manifests only.
- The desktop UI was checked with `flutter analyze`, `flutter test` and the API
  contract, but it was not clicked through on a live window in this environment.
