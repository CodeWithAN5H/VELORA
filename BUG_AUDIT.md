# VELORA — Full Application Audit & Bug Investigation

**Date:** 2026-12-30  
**Repository state audited:** branch `main`, HEAD `6d9a676` (clean working tree; no source files modified during this audit)  
**Scope:** Investigation and documentation only — no production fixes applied yet.

---

## 1. Executive Summary & Overall Health Assessment

VELORA has a clean, modular local-first architecture: a Python FastAPI backend (`services/api/velora_api/`) backed by `core/velora_core/` (SQLite storage, adapter-based TTS engine manager, job queue, FFmpeg audio/video processing, dubbing, workshop, projects, devhub) and a Flutter desktop client (`apps/desktop/lib/`), plus Python SDK, CLI, and MCP integrations.

However, the audit identified **31 distinct issues** across the audio pipeline, Flutter playback/state layer, model adapters, auth flow, UI controls, and backend event loop performance:

| Severity | Priority | Confirmed | Suspected / Unverified | Total |
| :--- | :---: | :---: | :---: | :---: |
| **Critical** | P0 | 6 | 0 | **6** |
| **High** | P1 | 10 | 0 | **10** |
| **Medium** | P2 | 10 | 3 | **13** |
| **Low** | P3 | 2 | 0 | **2** |
| **Total** | — | **28** | **3** | **31** |

### Health Assessment by Subsystem

| Subsystem | Health | Summary |
| :--- | :---: | :--- |
| **Audio Generation & Dubbing Pipeline** | 🔴 Poor | Multiple independent truncation layers confirmed (dubbing mix hard-crop, FFmpeg `-shortest`, overlapping segments, VoxCPM2 abrupt stop-head termination + reverted retry, aggressive 20 ms peak-based silence trim). |
| **Desktop Audio Playback & UI Responsiveness** | 🔴 Poor | `AudioService` is completely disconnected from `AppState`/UI notifications; subscriptions leak; paused audio restarts at 0:00; global `IndexedStack` + `context.watch<AppState>()` rebuilds all 8 screens on every tick; Voice Lab recording dialog spawns an exponential timer bomb; Dubbing Studio leaks `TextEditingController`s inside `build()`. |
| **Model Adapters & Voice Routing** | 🟠 Degraded | VoxCPM2 crashes whenever `seed` is provided (regression from revert `662ff63`); `pace_control` is declared but ignored; Dialogue Studio fails on non-cloning models like Piper; inline cues are silently ignored on unsupported models. |
| **Auth & Local Security** | 🟠 Degraded | Creating the first API key in Developer Hub locks out the desktop app itself in default `auth_mode="auto"`; PBKDF2 (120,000 rounds) runs synchronously on the FastAPI asyncio event loop. |
| **Studio Screens (UI vs. Backend Parity)** | 🟠 Degraded | Multiple dead/unwired controls across Settings, Dubbing Studio, Audio Workshop, Expression Lab, Dialogue Studio, and Developer Hub. |
| **Backend Architecture & Storage** | 🟡 Fair | Well-structured error model and SQLite schema, but `nvidia-smi` spawns on every 6s status poll, `list_models()` recursively scans multi-GB model directories on every call, temp files are written into `generated/`, and storage-override backups miss overridden paths. |
| **SDK / CLI / MCP** | 🟢 Good | Clean typed integration layer with live server tests in `tests/test_integrations.py`. |

### Recent Git Context Reviewed
- `6d9a676` — Documented open issue where dubbed voice cuts off at the end of a line.
- `4ed4024` — Default model voice fallback when no voice profile is assigned; export dub without original audio.
- `662ff63` — **Reverted `77e7997`** (`Retry VoxCPM2 synthesis when the clip ends abruptly`). This revert reintroduced both the VoxCPM2 `seed` crash (`VEL-003`) and the lack of abrupt-end recovery (`VEL-004`).
- `77e7997` — Removed unsupported `seed` kwarg and added abrupt-end retry for VoxCPM2.
- `615b93e`, `1dd437c`, `99b972a`, `59af7ed` — Prior Windows build, CUDA VoxCPM2 verification, and UI pass.

---

## 2. Verification Environment & Sandbox Limitations

This audit strictly distinguishes **Confirmed** evidence (inspected code, real logs, measured WAV files, targeted pytest run) from **Suspected / Needs Live Verification** items:

- **Completed in sandbox:**
  - Full read-through of backend Python modules (`core/velora_core/`, `services/api/velora_api/`), desktop Flutter app (`apps/desktop/lib/`), installed `voxcpm` internals (`.venv/Lib/site-packages/voxcpm/core.py`, `voxcpm2.py`), and test suite (`tests/`).
  - Real log inspection: `.local/dub-vox-home/logs/velora-api.log`.
  - Pure `numpy`/`soundfile`/`sqlite3` measurements of existing generated WAV/MP4 assets and SQLite DBs in `.local/dub-vox-home`, `.local/dub-home`, `.local/vox-home`, and `.smoke-home`.
  - Targeted `pytest tests/test_dialogue_workshop_units.py tests/test_dubbing.py -v` (3 passed, 6 failed strictly because FFmpeg is not on the sandbox `PATH` — `POST /v1/dubbing/jobs` returned `503 FFmpeg is not available on PATH`, and `POST /v1/voices` needed FFmpeg for 22050→24000 Hz resampling).
- **Not runnable inside sandbox (not assumed broken on host):**
  - `flutter analyze` / `flutter test` / live desktop launch (`flutter.bat` in `C:\src\flutter\bin` / `C:\dev\flutter\bin` is outside the sandbox).
  - `ffmpeg` / `ffprobe` live invocations (FFmpeg is absent from sandbox `PATH`).
  - Live `import voxcpm` / GPU inference (hangs in sandbox; model source was inspected directly instead).
  - Full `pytest -q` hung past 90s in the sandbox and was cancelled.

---

## 3. Root-Cause Pipeline Traces

### 3.1 Audio Truncation Pipeline Trace

The user reported missing final 2–3 words / clipped endings across multiple models. Tracing the entire pipeline shows **truncation is NOT a single bug — it occurs at multiple independent layers**:

```
Inference (VoxCPM2 / Piper)
  └─► [VEL-004] VoxCPM2 stop-head fires mid-phoneme (confirmed: -15.3 dB abrupt cutoff at 4.000s + log warnings)
  └─► [VEL-028] VoxCPM2 max_len token cap based on text length (suspected risk for slow/punctuation-heavy lines)
        │
        ▼
Raw Waveform → Chunk Assembly (GenerationService.synthesize)
  └─► [VEL-012] _trim_edge_silence() peak threshold -50 dB with only 20 ms pad (strips soft consonant tails)
        │
        ▼
Audio Processing (FFmpeg loudnorm, single-pass)
  └─► [VEL-027] Single-pass loudnorm=I=-16:TP=-1.5:LRA=11 (unverified tail/duration shift — needs live FFmpeg test)
        │
        ▼
Dubbing Timeline Assembly (DubbingService.mix)
  └─► [VEL-001] Hard-crops timeline at media.duration (confirmed: 85.1 ms dropped VoxCPM2, 65.2 ms dropped Piper)
  └─► [VEL-008] Adjacent segments overlap with no shift/ducking/warning (confirmed: +80.0 ms VoxCPM2, +198.1 ms Piper)
        │
        ▼
Muxing / Encoding (ffmpeg.mux_video)
  └─► [VEL-002] -shortest truncates audio at video stream duration (confirmed: 178.1 ms @ -35.2 dB VoxCPM2, 158.2 ms @ -23.0 dB Piper)
        │
        ▼
File Write / Loading (wav.py / AudioService._tempFile)
  └─► [VEL-020] .tmp.wav written inside generated/ during mix/load (concurrency hazard)
  └─► [VEL-016] Entire audio downloaded to RAM + synchronous flush:true write to %TEMP%, never cleaned up
        │
        ▼
Playback (AudioService + audioplayers_windows)
  └─► [VEL-005] AppState never forwards AudioService notifyListeners() → UI playhead/state stuck until 6s poll
  └─► [VEL-010] Paused playback restarts from 0:00 instead of resuming
  └─► [VEL-029] audioplayers_windows Media Foundation stop/play blocking behavior (suspected — needs live profiling)
```

### 3.2 UI Lag & Freeze Trace During Audio Playback

1. **Disjoint playback updates (`VEL-005`):** `AudioService` fires `notifyListeners()` on every position change, yet `AppState` never subscribes to `audio`, so the playhead freezes and jumps only every ~6 seconds when `_pollTimer` refreshes `AppState`.
2. **Global rebuild fan-out (`VEL-013`):** `shell.dart` uses `IndexedStack` keeping all 8 screens mounted, and every screen calls `context.watch<AppState>()`. When `AppState` updates (every 6s poll, 400ms job poll, toast, or sidebar toggle), all 8 screens rebuild simultaneously.
3. **Timer / controller leaks (`VEL-006`, `VEL-007`, `VEL-009`):** Recording in Voice Lab spawns `2^n` recursive `Future.delayed` timers inside `StatefulBuilder.builder()`. Dubbing Studio creates undisposed `TextEditingController`s inside `build()` and sends an un-debounced HTTP `PATCH` on every keystroke. `AudioService` leaks all 4 `StreamSubscription`s.
4. **Blocking I/O & main-thread contention (`VEL-016`, `VEL-014`):** Full audio bytes buffered into RAM and flushed synchronously to `%TEMP%`; backend runs `nvidia-smi` every 6s and 120k-round PBKDF2 synchronously on the asyncio event loop.

---

## 4. Detailed Findings

### P0 — Critical Severity

#### `VEL-001` — Dubbing `mix()` silently hard-crops audio past `media.duration`
- **Severity / Priority:** Critical / P0
- **Status:** Confirmed (code + measured WAV evidence)
- **Root Cause:** `DubbingService.mix()` allocates a fixed-length buffer sized to `media.duration` (`timeline = np.zeros(int(max(duration, 1.0) * target_sr), dtype=np.float32)`) and clips each segment write via `end = min(len(timeline), offset + len(mono))`. Any dubbed audio extending past the container's `media.duration` is silently discarded with no warning, fade, or error.
- **Measured Evidence:**
  - `.local/dub-vox-home` (`dub_dcd4f23f0a854d31`, VoxCPM2): `media.duration = 8.1730 s`, `seg#2` (`"Thank you for watching."`) runs `7.080 → 8.2581 s` → **85.1 ms (4,085 samples) silently dropped** (tail RMS `-42.8 dB`).
  - `.local/dub-home` (`dub_1f6d12513c574adb`, Piper): `seg#2` runs `7.080 → 8.2382 s` → **65.2 ms dropped** by `mix.wav`.
- **Reproduction Steps:** Create a dubbing job whose final segment ends near `media.duration`, generate speech slightly longer than the slot (without auto-fit or with >1.35× ratio), run `POST /v1/dubbing/jobs/{id}/mix`, and compare the last segment's WAV tail against `mix.wav`.
- **Affected Files:** `core/velora_core/dubbing/service.py:570-585`
- **Recommended Fix:** Size `timeline` to `max(duration, max_segment_end_seconds)` (and report overrun metadata in timing/mix responses). Surface an explicit sync warning when a dubbed soundtrack exceeds the source video duration, offering user-controlled choices (auto-fit tempo, freeze/pad last video frame on export, or accept clip). Do **not** silently drop samples or add arbitrary silence to hide truncation.
- **Regression Risk:** Medium — if exported video is shorter than the extended `mix.wav`, `VEL-002` must be fixed alongside this.
- **Regression Tests:** Unit test `mix()` where final segment extends 250 ms past `media.duration`; assert full segment waveform exists in `mix.wav` with zero cropped samples and overrun reported.

---

#### `VEL-002` — `ffmpeg.mux_video()` uses `-shortest`, truncating loud trailing speech at video stream duration
- **Severity / Priority:** Critical / P0
- **Status:** Confirmed (code + measured WAV/MP4 evidence)
- **Root Cause:** `mux_video()` appends `"-shortest"` to FFmpeg args. When the video stream is shorter than the container's reported audio/media duration (common with H.264/AAC MP4s), FFmpeg abruptly terminates the dubbed AAC track mid-word at the video stream's last frame.
- **Measured Evidence:**
  - `sample.mp4` video stream duration is `8.080 s` while `media.duration` is `8.173 s` and dubbed speech ends at `8.238–8.258 s`.
  - VoxCPM2 (`dub_dcd4f23f0a854d31`): **178.1 ms dropped** at `8.080 s` (tail RMS **`-35.2 dB`**).
  - Piper (`dub_1f6d12513c574adb`): **158.2 ms dropped** at `8.080 s` (tail RMS **`-23.0 dB`** — audible loud syllable cut off).
  - Output `asset_c863f85b2ded4b2f.mp4` is `8.080 s` vs `mix.wav` `8.173 s`.
- **Reproduction Steps:** Dub an MP4 whose video stream ends earlier than the final dubbed line (e.g. `sample.mp4`), export MP4, probe output audio duration vs `mix.wav` duration and last segment end time.
- **Affected Files:** `core/velora_core/audio/ffmpeg.py:160-175` (specifically `-shortest` at line `173`)
- **Recommended Fix:** Remove unconditional `-shortest`. Compare video stream duration and soundtrack duration prior to muxing: if audio is longer, either freeze/clone the final frame (`tpad=stop_mode=clone`) or require explicit user choice in the export dialog. Surface exact duration delta in the export metadata.
- **Regression Risk:** Medium — `-c:v copy` cannot be combined with `tpad`; only re-encode video when padding is actually needed (or explicitly document the chosen strategy).
- **Regression Tests:** Integration test with FFmpeg creating a 2.0 s video + 2.4 s sine-tone audio; assert muxed MP4 audio stream preserves the full 2.4 s tail energy (no energy cut at 2.0 s).

---

#### `VEL-003` — VoxCPM2 `seed` parameter crashes synthesis (`TypeError`)
- **Severity / Priority:** Critical / P0
- **Status:** Confirmed (code + upstream SDK source; regression from revert `662ff63`)
- **Root Cause:** `core/velora_core/model_adapters/voxcpm.py:148-149` passes `kwargs["seed"] = int(request.seed)` to `self._model.generate(**kwargs)`. However, the installed `.venv/Lib/site-packages/voxcpm/core.py` `_generate()` signature does **not** accept a `seed` parameter. Any request with a non-null seed raises `TypeError`, which line `158` catches and rewraps as `EngineUnavailableError`. Commit `77e7997` had fixed this, and revert `662ff63` reintroduced it.
- **Reproduction Steps:** Call `POST /v1/jobs` with `model_id: "voxcpm2"` and `"seed": 42`. Observed result: failure wrapped as `EngineUnavailableError: VoxCPM2 generation failed: ... unexpected keyword argument 'seed'`.
- **Affected Files:** `core/velora_core/model_adapters/voxcpm.py:143-159`
- **Recommended Fix:** Remove `kwargs["seed"]` and apply determinism via `torch.manual_seed(seed)` / `torch.cuda.manual_seed_all(seed)` (if `torch` is loaded) before calling `self._model.generate()`, or declare `seed` unsupported until upstream supports it.
- **Regression Risk:** Low — strictly eliminates a guaranteed runtime crash.
- **Regression Tests:** Unit test with a stubbed `_model.generate` matching upstream `voxcpm.core` signature verifying `seed=42` succeeds without passing an unknown kwarg.

---

#### `VEL-004` — VoxCPM2 premature stop-head termination (abrupt mid-phoneme cutoff) with reverted retry logic
- **Severity / Priority:** Critical / P0
- **Status:** Confirmed (code + real API log + measured WAV evidence)
- **Root Cause:** VoxCPM2's autoregressive stop head can terminate mid-phoneme (`voxcpm/model/voxcpm2.py:1098-1100`). Commit `77e7997` added an abrupt-end retry check, but `662ff63` reverted it, leaving no detection or retry when the model emits a dead-stop waveform ending at full speech volume.
- **Measured Evidence:**
  - `.local/dub-vox-home/logs/velora-api.log` (2026-12-30 `01:44:06`, `01:44:14`, `01:44:25`, `01:52:11`, `02:12:45`) explicitly logged `VoxCPM2 output ended abruptly (attempt 1/3..3/3)` prior to the revert.
  - `asset_db8e15e58a8a42ef.wav` (`dubbing`, VoxCPM2, exact `4.000 s`): last 400 ms in 50 ms RMS windows = `-19.4 | -24.5 | -17.5 | -33.2 | -36.5 | -40.3 | -18.2 | -15.3 dB`, `trail = 0 ms` — speech stopped dead at **`-15.3 dB`**.
- **Reproduction Steps:** Repeatedly generate multi-word lines with VoxCPM2 (especially dubbing segments) and inspect the RMS energy of the last 50 ms before any trimming.
- **Affected Files:** `core/velora_core/model_adapters/voxcpm.py:143-162`; upstream `.venv/Lib/site-packages/voxcpm/model/voxcpm2.py:1098-1100`
- **Recommended Fix:** Re-introduce a clean, well-bounded abrupt-end detector (measuring RMS in the final 30–50 ms of the *untrimmed* waveform) with retry budget and explicit warning metadata if all attempts still end abruptly — **without** adding fake silence or hiding the condition. Also log the final RMS and whether `stop_flag` triggered.
- **Regression Risk:** Medium — retries increase latency on affected lines; cap retries (e.g., max 2 retries) and report `truncated_warning: true` in asset metadata when unresolved.
- **Regression Tests:** Unit test with mocked `generate()` returning an abruptly truncated sine burst followed by a cleanly decaying burst; assert retry executes and final output is the clean take (and that persistent abrupt endings emit a warning flag).

---

#### `VEL-005` — Broken `AudioService` ↔ UI reactivity (playhead & playback state frozen until 6s poll)
- **Severity / Priority:** Critical / P0
- **Status:** Confirmed (code)
- **Root Cause:** `AppState` constructs `audio = AudioService(this.api)` (`apps/desktop/lib/state/app_state.dart:25-27`) but **never** registers `audio.addListener(notifyListeners)` and **never** provides `AudioService` separately via `ChangeNotifierProvider`. Meanwhile, `PlayerStrip` reads `context.watch<AppState>().audio` (`widgets/velora_widgets.dart:1056`). Therefore, all `notifyListeners()` calls from `AudioService` (`onPositionChanged`, `onDurationChanged`, `onPlayerStateChanged`, `onPlayerComplete`, `error`) go completely unheard by the widget tree! The playhead, timecode, and play/pause icon only repaint when an unrelated `AppState` event fires (typically the 6-second `_pollTimer`). In addition, `audio.error` is never displayed anywhere in the UI.
- **Reproduction Steps:** Click Play on any generated take in Generate, Voice Lab, Dubbing Studio, Dialogue Studio, or Audio Workshop. Observe the playhead and elapsed time staying frozen for up to 6 seconds while audio plays, then jumping abruptly.
- **Affected Files:** `apps/desktop/lib/state/app_state.dart:25-27`, `apps/desktop/lib/services/audio_service.dart:11-48`, `apps/desktop/lib/widgets/velora_widgets.dart:1056`
- **Recommended Fix:** Expose `AudioService` via its own `ChangeNotifierProvider` (preferred — avoids rebuilding all 8 screens on every audio position tick!) and have **only** `PlayerStrip` and play-state buttons listen to `AudioService` via `context.watch<AudioService>()` / `Selector` / `ListenableBuilder`. Render `audio.error` cleanly in a dismissible error banner or toast.
- **Regression Risk:** Low — strictly isolates high-frequency playback ticks from the rest of the app tree (fixing both broken reactivity *and* preventing rebuild storms).
- **Regression Tests:** Flutter widget test asserting `PlayerStrip` updates position and icon immediately upon `AudioService` position/state notifications without firing `AppState.notifyListeners()`.

---

#### `VEL-006` — Exponential timer bomb in Voice Lab recording dialog
- **Severity / Priority:** Critical / P0
- **Status:** Confirmed (code)
- **Root Cause:** In `apps/desktop/lib/screens/voice_lab_screen.dart:193-201`, `StatefulBuilder.builder` unconditionally schedules `Future.delayed(const Duration(milliseconds: 500), () => setDialogState(...))` on every rebuild while `!stop`. Each `setDialogState` rebuilds the builder, which schedules *another* timer while existing chains continue — producing **`2^n` concurrent timers** (after ~10 s, thousands of callbacks/sec), freezing and crashing the UI. Additionally, dismissing the dialog via Escape or clicking the backdrop never sets `stop = true`, so timers leak even after closing the dialog.
- **Reproduction Steps:** Open Voice Lab → Record Reference Audio and wait 10–15 seconds. UI CPU usage spikes exponentially and interactions freeze.
- **Affected Files:** `apps/desktop/lib/screens/voice_lab_screen.dart:186-231`
- **Recommended Fix:** Replace the recursive `Future.delayed` inside `builder` with a single `Timer.periodic` started once in a dedicated `StatefulWidget` dialog (with `dispose()` cancelling the timer regardless of how the dialog is dismissed).
- **Regression Risk:** Low.
- **Regression Tests:** Flutter widget test pumping the recording dialog for 5 seconds and verifying timer tick count grows linearly (~10 ticks, not `2^10`).

---

### P1 — High Severity

#### `VEL-007` — Dubbing Studio recreates and leaks `TextEditingController`s inside `build()` + un-debounced `PATCH` flood
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code)
- **Root Cause:** `apps/desktop/lib/screens/dubbing_studio_screen.dart:655-656` instantiates `sourceController` and `translatedController` directly inside `_buildInspector()` (called on every `build()`), never disposing them. Every 6-second poll or `setState` destroys user cursor position, focus, and in-progress edits while leaking controllers. Lines `733` and `742` invoke `_saveTranscriptFields` on every keystroke (`onChanged`) with zero debounce, flooding the backend with HTTP `PATCH` requests.
- **Reproduction Steps:** Open Dubbing Studio, select a segment, type inside "Adapted Dubbing Line" for >6 seconds. Cursor jumps/resets and network logs show one `PATCH` request per character typed.
- **Affected Files:** `apps/desktop/lib/screens/dubbing_studio_screen.dart:655-656`, `729-743`
- **Recommended Fix:** Store controllers in widget `State`, sync their text only when the selected segment ID changes (not on every rebuild), dispose them in `dispose()`, and debounce `_saveTranscriptFields` (e.g., 400 ms `Timer` + flush on blur/segment change).
- **Regression Risk:** Low.
- **Regression Tests:** Widget test typing across multiple rebuilds asserting cursor stays intact, controllers are disposed on unmount, and rapid typing triggers only 1 debounced `PATCH`.

---

#### `VEL-008` — Adjacent dubbing segments overlap with no warning, shift, or ducking
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code + measured WAV evidence)
- **Root Cause:** `DubbingService.mix()` (`core/velora_core/dubbing/service.py:572-583`) adds each segment directly into `timeline[offset:end] += mono[...]` with zero collision detection, overlap shifting, or crossfading. Earlier segments talk right over later segments and can cause clipping before `np.clip(-1.0, 1.0)`.
- **Measured Evidence:**
  - VoxCPM2 (`dub_dcd4f23f0a854d31`): `seg#1` runs `4.560 → 7.1600 s`, overlapping `seg#2` (`7.080 s`) by **+80.0 ms**.
  - Piper (`dub_1f6d12513c574adb`): `seg#0` runs `0.000 → 4.7581 s`, overlapping `seg#1` (`4.560 s`) by **+198.1 ms**.
- **Reproduction Steps:** Generate two consecutive dubbing segments where segment `i` exceeds its slot duration (`end - start`), then mix. Listen at the boundary of segment `i+1`.
- **Affected Files:** `core/velora_core/dubbing/service.py:572-598`
- **Recommended Fix:** Detect segment overlaps during both `generate_segment()` and `mix()`, report exact overlap ms per segment pair in UI metadata, and provide a configurable policy (warn + micro-crossfade vs. nudge start vs. auto-fit tempo). Avoid silent hard-cutting.
- **Regression Risk:** Low–Medium.
- **Regression Tests:** Unit test `mix()` with two overlapping segments confirming overlap warnings are returned and peak stays unclipped without losing spoken syllables.

---

#### `VEL-009` — Leaked `StreamSubscription`s in `AudioService._wire()`
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code)
- **Root Cause:** `apps/desktop/lib/services/audio_service.dart:26-48` attaches 4 listeners (`onPositionChanged`, `onDurationChanged`, `onPlayerStateChanged`, `onPlayerComplete`) without storing the returned `StreamSubscription` handles. `dispose()` (line `149`) calls `_player.dispose()` without cancelling those subscriptions.
- **Reproduction Steps:** Create and dispose `AudioService` instances (e.g., hot restart / widget tests / app teardown); stale stream callbacks can fire after disposal.
- **Affected Files:** `apps/desktop/lib/services/audio_service.dart:26-48`, `149-152`
- **Recommended Fix:** Store all 4 subscriptions in a `List<StreamSubscription<dynamic>>` and cancel every one before `_player.dispose()`. Guard `notifyListeners()` with a `_disposed` flag.
- **Regression Risk:** Low.
- **Regression Tests:** Unit test creating and disposing `AudioService` ensuring zero post-dispose notifications or exceptions.

---

#### `VEL-010` — Paused playback restarts from 0:00 instead of resuming
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code)
- **Root Cause:** `playAsset()` (`audio_service.dart:78`) and `playVoiceReference()` (`audio_service.dart:94`) guard with `if (currentKey == key && playing)` instead of `if (currentKey == key)`. When audio is paused (`playing == false`), clicking Play again bypasses `toggle()` and calls `_playFile()` → `_player.stop()` → resets `position = Duration.zero`.
- **Reproduction Steps:** Play any clip to 0:05, pause it, then click Play on the same clip. Playback jumps back to 0:00 instead of resuming from 0:05.
- **Affected Files:** `apps/desktop/lib/services/audio_service.dart:76-102`
- **Recommended Fix:** Check `if (currentKey == key) { await toggle(); return; }` (and guard `error != null` so failed clips retry cleanly).
- **Regression Risk:** Low.
- **Regression Tests:** Unit test verifying play → pause → play same key calls `resume()`, not `stop()` + `play()`.

---

#### `VEL-011` — Creating the first API key in Developer Hub locks out the desktop app in default `auth_mode="auto"`
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code + `tests/test_auth.py:6-27`)
- **Root Cause:** In default `auth_mode="auto"`, creating the first active API key activates authentication on all protected `/v1/*` routes (`services/api/velora_api/app.py:124-142`, verified by `tests/test_auth.py:18-21`). However, `ApiClient.apiKey` (`apps/desktop/lib/services/api_client.dart:26`) is **never populated anywhere** in `apps/desktop/lib/` — not from `VELORA_API_KEY` env var and not when creating a key in Developer Hub. The desktop app immediately starts failing all polls and actions with HTTP `401`.
- **Reproduction Steps:** Open Developer Hub on a fresh VELORA instance, create an API key, wait 6 seconds (or click any action). Every request fails with `401 A valid API key is required`.
- **Affected Files:** `apps/desktop/lib/services/api_client.dart:26`, `apps/desktop/lib/state/app_state.dart`, `apps/desktop/lib/screens/developer_hub_screen.dart`, `services/api/velora_api/app.py:124-142`
- **Recommended Fix:** (1) Read `Platform.environment['VELORA_API_KEY']` at startup in `ApiClient`. (2) Provide a clear UI prompt/field in Settings/Developer Hub to store the active key in memory/OS credential store when creating a key or upon `401` — or warn explicitly before creating the first key in `auto` mode.
- **Regression Risk:** Low — preserves server-side security guarantees in `tests/test_auth.py`.
- **Regression Tests:** API + client integration test verifying desktop client handles `401` cleanly with a key prompt and resumes after key entry; startup reads `VELORA_API_KEY` if present.

---

#### `VEL-012` — Aggressive `_trim_edge_silence()` strips soft consonant tails (20 ms peak padding)
- **Severity / Priority:** High / P1
- **Status:** Confirmed behavior (code + measured WAVs); suspected contributor to perceived word-ending loss across both models
- **Root Cause:** `core/velora_core/generation/service.py:132-144` uses a raw **sample-peak** threshold (`threshold_db=-50.0`, not RMS/frame energy) with only `pad = int(0.02 * sample_rate)` (20 ms) before/after. Dubbing hardcodes `trim_silence=True` (`dubbing/service.py:486`). Almost every measured WAV across both Piper and VoxCPM2 ends with exactly `trail = 17–20 ms`, leaving negligible margin for quiet trailing fricatives/plosives (`/s/`, `/t/`, `/f/`, `/k/`, breath releases).
- **Measured Evidence:**
  - `asset_69e52286c25641df.wav` (VoxCPM2 generate, `12.836 s`): `l50 = -33.2 dB`, `l10 = -87.9 dB`, `trail = 17 ms`.
  - `asset_6a1e37a43b654043.wav` (Piper generate, `2.935 s`): `l50 = -38.6 dB`, `l10 = -75.5 dB`, `trail = 20 ms`.
- **Reproduction Steps:** Synthesize utterances ending in soft consonants (`/s/`, `/f/`, `/t/`) with `trim_silence=True` vs `False` and compare trailing waveforms.
- **Affected Files:** `core/velora_core/generation/service.py:132-144`, `core/velora_core/dubbing/service.py:486`
- **Recommended Fix:** Switch from single-sample peak threshold to short-window RMS energy (e.g., 10–20 ms frames, `-55 dB` to `-60 dB` RMS) with a gentle trailing pad (e.g., 60–80 ms) plus a short 5–10 ms micro-fade-out to prevent clicks, **only** after confirming the model did not stop abruptly (`VEL-004`). Make dubbing respect user `trim_silence` preference rather than hardcoding `True`.
- **Regression Risk:** Low — preserves natural speech decay without injecting artificial silence to mask real truncation.
- **Regression Tests:** Unit test synthesizing a tone + low-level `-52 dB` consonant tail burst; assert trimming retains the full tail burst without slicing it off.

---

#### `VEL-013` — Global `IndexedStack` + `context.watch<AppState>()` causes 8-screen rebuild amplification
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code)
- **Root Cause:** `apps/desktop/lib/screens/shell.dart` uses `IndexedStack` to keep all 8 screens alive, and every screen (plus multiple shell widgets) calls `context.watch<AppState>()`. Every 6s status poll, 400ms job poll, toast, or notification rebuilds the entire mounted application simultaneously. In addition, `generate_screen.dart` attaches `_scriptController.addListener(() => setState(() {}))`, rebuilding the entire Generate screen (sliders, dropdowns, waveform, history) on every keystroke or caret movement.
- **Reproduction Steps:** Enable Flutter DevTools "Highlight Repaints" or Profile mode; type in Generate script box or let the 6s status poll tick and observe full-app rebuilds.
- **Affected Files:** `apps/desktop/lib/screens/shell.dart`, `apps/desktop/lib/state/app_state.dart`, `apps/desktop/lib/screens/generate_screen.dart`
- **Recommended Fix:** Use `Selector<AppState, T>` for granular slices (or split `AppState` into focused notifiers: `ConnectionState`, `JobState`, `LibraryState`, `AudioService`). In `GenerateScreen`, wrap only the character/word counter badge in `ValueListenableBuilder<TextEditingValue>`.
- **Regression Risk:** Low–Medium — requires careful audit that every screen still updates on its own slice.
- **Regression Tests:** Widget rebuild-counter tests verifying status polls do not rebuild inactive screens and typing in `GenerateScreen` does not rebuild the Inspector or History panels.

---

#### `VEL-014` — Backend blocks asyncio event loop with sync PBKDF2 and repeated `nvidia-smi` / `rglob("*")` calls
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code)
- **Root Cause:**
  1. `core/velora_core/security/keys.py:13, 66-76` runs 120,000-round `hashlib.pbkdf2_hmac` synchronously inside `async def auth_and_logging` middleware (`services/api/velora_api/app.py:116-135`), blocking the FastAPI event loop on every authenticated request.
  2. `core/velora_core/model_manager/manager.py:25-56` executes an `nvidia-smi` subprocess on every `/v1/status` poll (every 6 s from desktop) and **twice** per `/v1/gpu` request (`services/api/velora_api/routes/system.py:72`).
  3. `ModelManager.list_models()` instantiates adapters, calls `check_environment()`, and recursively `rglob("*")`s multi-GB model directories on every request.
- **Reproduction Steps:** Create an API key and issue concurrent requests; measure API latency spikes during `nvidia-smi` and PBKDF2 execution.
- **Affected Files:** `core/velora_core/security/keys.py:13-76`, `services/api/velora_api/app.py:116-135`, `core/velora_core/model_manager/manager.py:25-56`, `services/api/velora_api/routes/system.py:72`
- **Recommended Fix:** Run key verification via `asyncio.to_thread` (and cache valid key hash lookups briefly with invalidation on revoke/delete). Cache `gpu_info()` for 3–5 s and fix `/v1/gpu` to call `app.models.status()` once. Cache `list_models()` environment/size checks and invalidate on install/delete/load.
- **Regression Risk:** Low — short TTL cache keeps UI telemetry fresh while cutting CPU/subprocess overhead sharply.
- **Regression Tests:** Unit test asserting `/v1/gpu` invokes `gpu_info()` at most once and cached `gpu_info()` doesn't respawn `nvidia-smi` within TTL.

---

#### `VEL-015` — Dialogue Studio breaks on non-cloning models (Piper) and corrupts global character voice mapping
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code)
- **Root Cause:**
  1. `projects/manager.py` (`_line_request`) always forwards `voice_id` even when the active model has `zero_shot_cloning=False` (e.g., Piper), causing every line generation to fail with `CapabilityError`.
  2. In `apps/desktop/lib/screens/dialogue_studio_screen.dart`, changing a single line's voice in the Line Inspector also overwrites `character['voice_id']` globally.
  3. Line Inspector reads nonexistent `selectedLine['character_voice_id']` and labels the scene-wide `_gapMs` slider under `Lead Pause`.
  4. `batch_generate()` passes `ctx=None`, disabling mid-line cancellation.
  5. `_playScene()` leaks a new stitched WAV asset on every click; `_controllers` map never prunes on scene/project switch; dialog `TextEditingController`s are never disposed.
- **Reproduction Steps:** Open Dialogue Studio with Piper selected, add a character and line, and click Generate → fails with `CapabilityError`. Change a line's voice in the Inspector and observe other lines by that character change voice too.
- **Affected Files:** `core/velora_core/projects/manager.py`, `apps/desktop/lib/screens/dialogue_studio_screen.dart`
- **Recommended Fix:** Apply the same non-cloning fallback used by Dubbing Studio (`4ed4024`) in `_line_request()`, separate per-line voice override from global character voice mapping, wire `ctx` into `batch_generate()`, fix labels/field keys, and clean up temporary stitched playback assets & controllers.
- **Regression Risk:** Low–Medium.
- **Regression Tests:** Backend unit test generating a dialogue line on Piper with `zero_shot_cloning=False`; widget test verifying editing one line's voice does not mutate sibling lines unless explicitly requested.

---

#### `VEL-016` — `AudioService._tempFile()` buffers full files into RAM, blocks with `flush: true`, and leaks disk cache indefinitely
- **Severity / Priority:** High / P1
- **Status:** Confirmed (code)
- **Root Cause:** `apps/desktop/lib/services/audio_service.dart:64-72` downloads the entire audio asset into RAM (`api.assetBytes()`), writes it synchronously to `%TEMP%` with `flush: true`, and caches it in `_cache` forever — never evicting on size limit, never removing on asset deletion, and never cleaning up in `dispose()`.
- **Reproduction Steps:** Play 50 large WAVs in sequence; `%TEMP%/velora_asset_*.wav` grows unbounded and RAM spikes per file load.
- **Affected Files:** `apps/desktop/lib/services/audio_service.dart:64-72`
- **Recommended Fix:** Stream HTTP response directly to disk (`http.Client.send` → `IOSink`), remove forced `flush: true` where unnecessary (or use async sink close), cap cache size (LRU eviction), and remove temp files when assets are deleted or app exits.
- **Regression Risk:** Low.
- **Regression Tests:** Unit test asserting LRU eviction removes oldest temp files beyond cap and `deleteAsset` clears corresponding cache entry.

---

### P2 — Medium Severity

#### `VEL-017` — `VELORA_FFMPEG_BIN` / `VELORA_FFMPEG` / `VELORA_FFPROBE` env vars completely ignored
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Cause:** `core/velora_core/audio/ffmpeg.py:13-15` implements `_binary(name)` solely as `return shutil.which(name)`, ignoring `VELORA_FFMPEG_BIN` (even though its own error hint on line `29` instructs users to set `VELORA_FFMPEG_BIN`!).
- **Affected Files:** `core/velora_core/audio/ffmpeg.py:13-29`
- **Recommended Fix:** Check `os.environ.get("VELORA_FFMPEG_BIN")` / `VELORA_FFMPEG` / `VELORA_FFPROBE` (handling both directory and executable paths) before falling back to `shutil.which(name)`.
- **Regression Tests:** Unit test mocking `shutil.which` returning `None` while `VELORA_FFMPEG_BIN` points to a valid stub executable.

---

#### `VEL-018` — VoxCPM2 `pace_control=True` declared in catalog but `request.pace` is ignored
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Cause:** `core/velora_core/model_adapters/catalog.py:99` declares `pace_control=True` for `voxcpm2`, but `core/velora_core/model_adapters/voxcpm.py:135-152` never reads `request.pace`.
- **Affected Files:** `core/velora_core/model_adapters/catalog.py:99`, `core/velora_core/model_adapters/voxcpm.py:135-152`
- **Recommended Fix:** Either set `pace_control=False` (honest capability declaration) or apply post-synthesis pitch-preserving time-stretch (`atempo`) when `request.pace != 1.0`.
- **Regression Tests:** Unit test verifying `request.pace=1.2` either scales duration ~`1/1.2` or returns honest capability state.

---

#### `VEL-019` — Inline cues (`[calm]`, `[emphasis]`) silently ignored on models lacking support
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Cause:** `validate_controls()` in `core/velora_core/generation/service.py` checks top-level `request.emotion` / `request.emphasis`, not per-segment cue overrides created by `parse_cues()`.
- **Affected Files:** `core/velora_core/generation/service.py:306-315`
- **Recommended Fix:** Validate parsed segment cues against model capabilities and surface warnings (in response metadata + UI badge) when cues are ignored or unsupported.
- **Regression Tests:** Unit test generating `"Hello [calm] world [emphasis]"` on Piper and asserting warnings list unsupported cues.

---

#### `VEL-020` — `wav.load_audio()` writes `.tmp.wav` inside `generated/` directory
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Cause:** `core/velora_core/audio/wav.py:28` constructs `tmp = path.with_name(f".{path.stem}.{target_sr}.tmp.wav")` inside the source file's directory (typically `generated/`). Concurrent reads of the same asset at the same `target_sr` race on the same temp filename and pollute `generated/`.
- **Affected Files:** `core/velora_core/audio/wav.py:25-34`
- **Recommended Fix:** Write conversion temp files into a dedicated cache directory with a unique suffix (`tempfile.NamedTemporaryFile(dir=cache_dir, suffix=".wav", delete=False)`).
- **Regression Tests:** Concurrent `load_audio(same_path, target_sr=48000)` test verifying zero `FileNotFoundError` / corruption and no `.tmp.wav` left in `generated/`.

---

#### `VEL-021` — Settings screen mismatches, dead slider, un-debounced `PUT`s, and unimplemented preferences
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Causes (`apps/desktop/lib/screens/settings_screen.dart`):**
  1. `Waveform Detail` slider (lines `437-440`): `onChanged: (v) => setState(() {})` never updates any local state variable — slider snaps back during drag.
  2. Models list (line `466`): reads `m['languages']` instead of `m['capabilities']['supported_languages']` → always renders `"language-agnostic"`.
  3. Download progress (lines `464, 471, 515`): reads `download['progress']` (absent) instead of `download['percent']` (0..100) → badge stays stuck at `0%` and progress bar stays indeterminate.
  4. `Unload model after idle` slider fires `PUT /v1/settings` while dragging, **and idle unloading is never implemented anywhere in the backend**.
  5. `Max queued jobs` fires un-debounced `PUT` on every drag tick.
  6. `keep_history`, `redact_text_in_logs`, and `check_on_start` are persisted in prefs but never enforced anywhere.
  7. `BackupManager` (`core/velora_core/context.py`) uses `self.home` rather than `storage.dir("generated")` / `storage.dir("voices")` when storage overrides are configured.
- **Affected Files:** `apps/desktop/lib/screens/settings_screen.dart:430-630`, `core/velora_core/context.py`, `core/velora_core/model_manager/manager.py`
- **Recommended Fix:** Fix key paths (`supported_languages`, `percent`), keep local slider draft state and save only on `onChangedEnd`, implement idle model unload timer + `keep_history` / `redact_text_in_logs` (or mark unimplemented), and make `BackupManager` read resolved `StorageManager` directories.
- **Regression Tests:** Widget tests for slider drag + Models card displaying real language count & download percent; backend test for `BackupManager` with overridden storage dirs.

---

#### `VEL-022` — Dubbing Studio UI defects (dead filename input, wrong export enable guard, un-cancellable `generate_all`)
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Causes:**
  1. Export dialog `Filename` `TextEditingController` is never passed to `exportDubbing()` and never disposed.
  2. `Export MP4…` button enable logic checks `app.audio.currentKey == null && seg?['audio_asset_id'] == null` rather than whether any segment has audio.
  3. `DubbingService.generate_all()` (`core/velora_core/dubbing/service.py:552`) passes `ctx=None` to `generate_segment()`, preventing mid-segment cancellation.
  4. `generate_segment()` calls `synthesize(..., auto_master=False)` (`dubbing/service.py:485`), and `mix()` applies no dialogue loudness normalization — dubbed dialogue can sound much quieter/inconsistent vs. Generate output.
  5. Full-file RAM buffering on video upload (`dubbing_studio_screen.dart` `readAsBytes()`, `routes/dubbing.py` `await file.read()`).
- **Affected Files:** `apps/desktop/lib/screens/dubbing_studio_screen.dart`, `core/velora_core/dubbing/service.py:485, 552, 562-600`, `services/api/velora_api/routes/dubbing.py`
- **Recommended Fix:** Wire `filename` into `exportDubbing()` and dispose controller; enable export whenever `_segments.any((s) => s['audio_asset_id'] != null)`; pass `ctx` into `generate_segment()`; normalize dialogue loudness consistently in `mix()`; stream uploads to disk.
- **Regression Tests:** Cancel test mid-`generate_all`; export test checking custom filename is honored; widget test verifying `Export MP4…` enabled state independently of selected segment.

---

#### `VEL-023` — Audio Workshop dead stitch format selector, forced mono downmix, and leaked temp export assets
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Causes:**
  1. `_stitchFormat` dropdown (`apps/desktop/lib/screens/audio_workshop_screen.dart:623-627`) is dead — never passed to `api.workshopStitch()` (which lacks an `outputFormat` parameter).
  2. Library list reads `asset['format']` which backend doesn't return → always displays `"WAV"` even for MP3/FLAC/OGG.
  3. `core/velora_core/audio_workshop/workshop.py:113` unconditionally calls `wav.to_mono(samples)`, destroying stereo even when `Channels = "Keep source"`.
  4. `_exportSelected` leaks temporary exported assets in DB/disk (never deleted after save/cancel).
  5. `silence_gaps` always uses hardcoded `threshold_db=-44.0` (`workshop.py:87`).
- **Affected Files:** `apps/desktop/lib/screens/audio_workshop_screen.dart:620-630`, `core/velora_core/audio_workshop/workshop.py:87, 113`
- **Recommended Fix:** Pass `output_format` to `workshopStitch()`, return `format` from backend asset info, preserve channels unless mono is requested, delete temporary exported assets after copy/cancel, and expose threshold parameter.
- **Regression Tests:** Workshop test stitching two clips to MP3; stereo preservation test confirming 2-channel input stays 2-channel when `channels=None`.

---

#### `VEL-024` — Expression Lab missing voice selector, unfiltered models, and dead `Emphasis Weight` slider
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Causes:** No voice dropdown (silently picks `app.usableVoices.first`); model dropdown fails to filter `environment_ready == true`; `Emphasis Weight` slider uses an empty no-op `onChanged: (_) {}`.
- **Affected Files:** `apps/desktop/lib/screens/expression_lab_screen.dart`
- **Recommended Fix:** Add voice selector, filter models by `environment_ready == true` (matching Generate screen), and either wire `Emphasis Weight` to backend `emphasis_weight` or clearly disable/remove it until backend supports it.
- **Regression Tests:** Widget test confirming voice choice reaches API request and unavailable models cannot be selected.

---

#### `VEL-025` — Desktop app never connects to `/v1/ws` WebSocket event stream
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Cause:** Despite `PROGRESS.md` noting WebSocket events, `apps/desktop/lib/` contains zero WebSocket client code. Everything relies on 6-second `/v1/status` polling and 400 ms `/v1/jobs/{id}` polling.
- **Affected Files:** `apps/desktop/lib/services/api_client.dart`, `apps/desktop/lib/state/app_state.dart`
- **Recommended Fix:** Connect to `ws://127.0.0.1:{port}/v1/ws` (with auth key if configured) for job progress, model download progress, and model status events, keeping low-frequency polling only as reconnect fallback.
- **Regression Tests:** Integration test verifying UI receives `job.progress` and `model.download.*` events over WebSocket without 400 ms polling.

---

#### `VEL-026` — VoxCPM2 download cannot be cancelled mid-flight
- **Severity / Priority:** Medium / P2
- **Status:** Confirmed (code)
- **Root Cause:** `ModelManager._do_download()` invokes Hugging Face `snapshot_download()` without checking/propagating the `cancel` event (`core/velora_core/model_manager/manager.py:290-300`). Cancellation only takes effect *after* the entire 4.5 GB download completes.
- **Affected Files:** `core/velora_core/model_manager/manager.py:285-320`
- **Recommended Fix:** Download files individually with streaming chunks checking `cancel.is_set()`, or run `snapshot_download` in a cancellable subprocess/worker so Cancel terminates immediately and cleans `tmp_target`.
- **Regression Tests:** Mocked download test asserting `cancel.set()` aborts before completion and deletes partial `tmp_target`.

---

#### `VEL-027` — Single-pass `ffmpeg.loudnorm` tail/duration behavior unverified
- **Severity / Priority:** Medium / P2
- **Status:** Suspected — Needs Live Verification (FFmpeg absent from sandbox `PATH`)
- **Root Cause / Risk:** `core/velora_core/audio/ffmpeg.py:137-155` runs single-pass `loudnorm=I=-16.0:TP=-1.5:LRA=11`. Single-pass EBU R128 `loudnorm` uses a dynamic lookahead/buffer that can alter trailing gain/envelope or slightly shift effective duration on short clips (<3 s).
- **Affected Files:** `core/velora_core/audio/ffmpeg.py:137-155`
- **Recommended Fix:** Benchmark input vs. output duration and final 100 ms RMS envelope on 1 s, 3 s, and 10 s speech clips with live FFmpeg. Prefer two-pass linear `loudnorm` (`measured_I`, `measured_TP`, `linear=true`) when accurate loudness & faithful envelope preservation matter.
- **Regression Tests:** FFmpeg test verifying `|len(out) - len(in)| < 5 ms` and trailing syllable envelope preservation after `loudnorm`.

---

#### `VEL-028` — VoxCPM2 `max_len` token cap scales linearly with text length
- **Severity / Priority:** Medium / P2
- **Status:** Suspected — Needs Live Verification (read from upstream `voxcpm2.py:926`)
- **Root Cause / Risk:** Upstream `.venv/Lib/site-packages/voxcpm/model/voxcpm2.py:926` computes `max_len=min(int(target_text_length * retry_badcase_ratio_threshold + 10), max_len)`. Very short texts delivered slowly, with pauses, or containing punctuation/abbreviations could hit `max_len` before finishing speech.
- **Affected Files:** `core/velora_core/model_adapters/voxcpm.py`, upstream `voxcpm/model/voxcpm2.py:926`
- **Recommended Fix:** During live GPU testing, log generated duration vs. `target_text_length` and whether VoxCPM2 exited via `max_len` vs. `stop_flag`. Expose/tune `retry_badcase_ratio_threshold` or expand punctuation-heavy text (e.g., numbers/acronyms) before inference.
- **Regression Tests:** Live GPU test with slow-paced short strings (`"Wait… no."`, `"Dr. A.B. Smith."`) verifying `stop_flag` completes cleanly before `max_len`.

---

#### `VEL-029` — `audioplayers_windows` Media Foundation blocking/jitter under rapid stop/play
- **Severity / Priority:** Medium / P2
- **Status:** Suspected — Needs Live Verification (Windows Flutter runtime unavailable in sandbox)
- **Root Cause / Risk:** `AudioService._playFile()` calls `await _player.stop()` followed immediately by `await _player.play(DeviceFileSource(...))` on `audioplayers_windows`. Media Foundation teardown/creation on Windows can stall or drop frames on the platform thread when switching clips rapidly, compounding `VEL-005` / `VEL-013`.
- **Affected Files:** `apps/desktop/lib/services/audio_service.dart:50-62`
- **Recommended Fix:** Profile in Flutter DevTools timeline once `VEL-005` and `VEL-013` are fixed. Measure frame times during play/pause/seek/switch; consider `just_audio` or `media_kit` only if `audioplayers_windows` itself causes >16 ms frame drops after state isolation.
- **Regression Tests:** Manual/automated Windows frame-time benchmark during rapid clip switching and 30-second continuous playback.

---

### P3 — Low Severity

#### `VEL-030` — Generate Screen Output Dock shows live `_take` / `_autoMaster` instead of selected history item metadata
- **Severity / Priority:** Low / P3
- **Status:** Confirmed (code)
- **Root Cause:** `apps/desktop/lib/screens/generate_screen.dart:595` always renders `_autoMaster ? 'Mastered' : 'Ready'` (and `Take #$_take`) even when inspecting a previously generated history item whose own metadata differs.
- **Affected Files:** `apps/desktop/lib/screens/generate_screen.dart:595`
- **Recommended Fix:** Read mastering state and metadata directly from `asset['meta']`.
- **Regression Tests:** Widget test toggling `_autoMaster` after selecting an older history asset and confirming the badge reflects the asset's stored metadata.

---

#### `VEL-031` — Developer Hub cURL snippet fails with HTTP 422 on Piper
- **Severity / Priority:** Low / P3
- **Status:** Confirmed (code)
- **Root Cause:** `apps/desktop/lib/screens/developer_hub_screen.dart:333-336` generates a cURL snippet passing `"model": "piper-en-us-lessac-medium"` with `"voice": "en_US-lessac-medium"`. Because Piper's `builtin_voices` list is empty, the API rejects it with HTTP `422 Unknown voice or built-in voice`.
- **Affected Files:** `apps/desktop/lib/screens/developer_hub_screen.dart:333-336`
- **Recommended Fix:** Omit `"voice"` for single-voice Piper models (or populate it from the first valid voice/model default). Also add `TimeoutException` handling to `ApiClient._multipart` and `_bytes` (`apps/desktop/lib/services/api_client.dart:91-118`).
- **Regression Tests:** Test executing the exact generated cURL payload against a test server with Piper loaded (or validating schema + voice lookup).

---

## 5. Additional Code Hygiene & Minor Notes Observed
- `apps/desktop/lib/screens/shell.dart` — `_AnimatedNavIcon` runs an infinite `AnimationController.repeat(reverse: true)` on the Generate tab and ignores the user's `reducedMotion` setting.
- `apps/desktop/lib/services/api_client.dart:91-118` — `_multipart()` and `_bytes()` catch `SocketException` but do **not** catch `TimeoutException` or `http.ClientException` (unlike `_json()`).
- `apps/desktop/lib/screens/generate_screen.dart` — `initDefaults()` loads `default_emotion: 'calm'` even when Piper is selected (guarded on submit, can surprise users when switching to VoxCPM2).
- `apps/desktop/lib/screens/settings_screen.dart` — Storage locations use plain text fields without a native folder picker.
- `apps/desktop/lib/screens/developer_hub_screen.dart` — Confirmed `GET /v1/logs` (`services/api/velora_api/routes/devhub.py:42-55`) correctly maps SQLite column names (`status`→`status_code`, `ts`→`created_at`, `latency_ms`→`duration_ms`), so the Developer Hub request logs table has no schema mismatch.

---

## 6. Test Suite Gap Analysis

Reviewed `tests/conftest.py`, `tests/test_auth.py`, `tests/test_piper_generation.py`, `tests/test_voices_workshop.py`, `tests/test_integrations.py`, `tests/test_dialogue_workshop_units.py`, and `tests/test_dubbing.py`:

- **Well covered:** Auth mode matrix (`auto`/`required`/`off`), Piper end-to-end TTS/pause gaps/dubbing default voice, Voice import/validation, Audio Workshop basics, SDK/CLI/MCP happy paths.
- **Missing critical coverage:**
  1. **Zero tail-energy / non-truncation assertions** in `test_piper_generation.py` and `test_dubbing.py` (tests check `duration > 0.3`, not whether the last 100 ms dropped loudly or exceeded `media.duration` / video stream duration).
  2. **Zero overlap-detection assertions** in `test_dubbing.py`.
  3. **Zero VoxCPM2 adapter unit tests** (which would have caught `VEL-003` `seed` crash immediately via a mocked upstream signature!).
  4. **Zero FFmpeg `loudnorm` / `mux_video` duration-preservation tests.**
  5. **Zero Flutter widget tests** for `AudioService` notifications, `PlayerStrip` updates, Voice Lab timer behavior, Dubbing Studio controller lifecycle, or Settings slider/field bindings (only default `test/widget_test.dart` exists).
  6. **Zero `AudioService` cache/subscription leak tests.**

---

## 7. Prioritized Implementation Plan

Do not begin fixes until this audit is reviewed and approved. Recommended execution order:

### Phase 1 — Critical Crashes & Audio Truncation (P0)
1. **Fix `VEL-003`** — Remove unsupported `seed` kwarg in `voxcpm.py` (apply via `torch.manual_seed` when available).
2. **Fix `VEL-004`** — Restore bounded abrupt-end detection & retry in `voxcpm.py` (with metadata warning if unresolved; no fake silence).
3. **Fix `VEL-001` & `VEL-008`** — Expand dubbing `mix()` timeline to cover full segment end times; add overlap & overrun reporting and optional policy (warn/nudge/auto-fit).
4. **Fix `VEL-002`** — Remove unconditional `-shortest` in `ffmpeg.mux_video()`; surface video/audio duration mismatch and support explicit frame-pad/freeze option.
5. **Fix `VEL-012`** — Upgrade `_trim_edge_silence()` to short-window RMS with gentle trailing pad (60–80 ms) and micro-fade; stop hardcoding `trim_silence=True` in dubbing.
6. **Verify `VEL-027` & `VEL-028`** live with FFmpeg + GPU VoxCPM2 once Phase 1 fixes are in.

### Phase 2 — Audio Playback Reactivity & UI Freezes (P0/P1)
7. **Fix `VEL-005`, `VEL-009`, `VEL-010`, `VEL-016`** — Provide `AudioService` directly (isolate from `AppState`), store/cancel all 4 `StreamSubscription`s, fix paused-resume bug, render `audio.error`, stream temp files with LRU cleanup.
8. **Fix `VEL-006`** — Replace Voice Lab recursive `Future.delayed` timer bomb with a single `StatefulWidget` dialog managing one `Timer.periodic`.
9. **Fix `VEL-007`** — Move Dubbing Studio `TextEditingController`s into `State`, dispose properly, debounce transcript `PATCH`.
10. **Fix `VEL-013`** — Introduce `Selector` / split notifiers to stop 8-screen rebuild amplification; scope `GenerateScreen` script listener to the counter widget.
11. **Profile `VEL-029`** in Flutter DevTools after items 7–10 land.

### Phase 3 — Model/Voice/Auth Parity & Dead Controls (P1/P2)
12. **Fix `VEL-011`** — Read `VELORA_API_KEY` env var in `ApiClient` + handle `401` / first-key creation UX cleanly.
13. **Fix `VEL-015`** — Non-cloning fallback + per-line vs. character voice separation + `ctx` cancellation + cleanup in Dialogue Studio.
14. **Fix `VEL-014`** — `asyncio.to_thread` PBKDF2, TTL-cache `gpu_info()`, single call in `/v1/gpu`, cache `list_models()` scan.
15. **Fix `VEL-017`–`VEL-024`, `VEL-026`** — `VELORA_FFMPEG_BIN` support, `pace_control` parity, inline cue warnings, `.tmp.wav` cache path, Settings bugs, Dubbing Studio export filename/enable guard/dialogue loudness, Audio Workshop stitch format/stereo preservation/temp export cleanup, Expression Lab voice selector/model filter/emphasis slider, cancellable model downloads.

### Phase 4 — Real-Time Events, Polish & Regression Suite (P2/P3)
16. **Fix `VEL-025`** — Connect desktop client to `/v1/ws` WebSocket with reconnect fallback.
17. **Fix `VEL-030`, `VEL-031`** + minor hygiene (`reducedMotion` nav icon, `_multipart`/`_bytes` timeouts, storage folder picker).
18. **Build regression test suite** covering every gap listed in Section 6 (tail energy, dubbing duration/overlap, mocked VoxCPM2 `seed` & abrupt-end retry, FFmpeg `loudnorm`/`mux_video`, Flutter widget & `AudioService` tests).

---

## 8. Implementation Progress Tracker

| Issue | Phase | Status | Files Changed | Tests / Verification | Remaining Limitations |
| :--- | :---: | :---: | :--- | :--- | :--- |
| `VEL-001` | 1 | **Fixed** (unit-verified; live host FFmpeg/dub pending) | `core/velora_core/dubbing/service.py`, `tests/test_audio_integrity.py` | `test_dubbing_mix_preserves_overrun_and_reports_overlaps` PASSED (full 2.30 s kept, `overrun_ms >= 295.0`) | Re-test end-to-end with real FFmpeg + VoxCPM2/Piper dubbing jobs on Windows host. |
| `VEL-002` | 1 | **Fixed** (mock-verified; live host FFmpeg mux pending) | `core/velora_core/audio/ffmpeg.py`, `core/velora_core/dubbing/service.py`, `tests/test_audio_integrity.py` | `test_mux_video_never_uses_shortest_and_pads_when_audio_longer` PASSED; `test_mux_video_stream_copies_when_audio_fits_video` PASSED | Verify actual `tpad=stop_mode=clone` H.264/AAC MP4 output with live `ffmpeg`/`ffprobe` on Windows host. |
| `VEL-003` | 1 | **Fixed & Verified** (unit) | `core/velora_core/model_adapters/voxcpm.py`, `tests/test_voxcpm_adapter.py` | `test_seed_is_not_passed_to_voxcpm_generate` PASSED (`seed` omitted, `torch.manual_seed` + `cuda.manual_seed_all` invoked) | Live GPU seed determinism check pending host run. |
| `VEL-004` | 1 | **Fixed** (unit-verified; live GPU pending) | `core/velora_core/model_adapters/voxcpm.py`, `core/velora_core/generation/service.py`, `core/velora_core/dubbing/service.py`, `tests/test_voxcpm_adapter.py`, `tests/test_audio_integrity.py` | All 7 tests in `test_voxcpm_adapter.py` + `test_generation_propagates_truncated_warning_from_adapter` PASSED | Live RTX 3060 VoxCPM2 run needed to confirm real-world retry rate & warning propagation. |
| `VEL-008` | 1 | **Fixed** (unit-verified) | `core/velora_core/dubbing/service.py`, `tests/test_audio_integrity.py` | `test_dubbing_mix_preserves_overrun_and_reports_overlaps` PASSED (`overlaps` logged/stored + peak limited <= 0.99) | UI surface for `meta.last_mix.overlaps` / `overrun_ms` remains to be wired. |
| `VEL-012` | 1 | **Fixed** (unit-verified) | `core/velora_core/generation/service.py`, `core/velora_core/dubbing/service.py`, `tests/test_audio_integrity.py` | `test_trim_edge_silence_preserves_soft_consonant_tail_and_pad` PASSED; `test_trim_edge_silence_handles_empty_silent_and_stereo` PASSED | Listening check on real fricatives/plosives (`/s/`, `/t/`, `/f/`, `/k/`) pending host run. |
| `VEL-005` | 2 | **Fixed & Verified** (widget test) | `apps/desktop/lib/main.dart`, `apps/desktop/lib/state/app_state.dart`, `apps/desktop/lib/widgets/velora_widgets.dart`, `apps/desktop/test/phase2_playback_test.dart` | `flutter analyze` 0 errors/0 warnings; `flutter test` 4/4 PASSED (`PlayerStrip` updates on `AudioService` ticks with `0` `AppState` notifications; inline error rendered) | Host listening/visual check pending. |
| `VEL-006` | 2 | **Fixed** (analyze-verified; live mic pending) | `apps/desktop/lib/screens/voice_lab_screen.dart` | Dedicated `_RecordingDialog` `StatefulWidget` with single `Timer.periodic` cancelled in `dispose()` | Live mic recording soak test on Windows host pending. |
| `VEL-007` | 2 | **Fixed** (analyze-verified) | `apps/desktop/lib/screens/dubbing_studio_screen.dart`, `apps/desktop/lib/widgets/velora_widgets.dart` | Persistent `_sourceController`/`_translatedController` + `FocusNode`s + 400 ms debounced save + flush on switch/dispose | Host typing/cursor check pending. |
| `VEL-009` | 2 | **Fixed & Verified** (unit test) | `apps/desktop/lib/services/audio_service.dart`, `apps/desktop/test/phase2_playback_test.dart` | All 4 `StreamSubscription`s stored in `_subs`, cancelled in `dispose()`, `_disposed` guard on notify | — |
| `VEL-010` | 2 | **Fixed** (analyze-verified; host playback pending) | `apps/desktop/lib/services/audio_service.dart` | `playAsset`/`playVoiceReference` check `currentKey == key && error == null` to resume paused playback | Live pause/resume verification on Windows host pending. |
| `VEL-013` | 2 | **Fixed** (analyze-verified) | `apps/desktop/lib/screens/shell.dart`, `apps/desktop/lib/screens/generate_screen.dart`, `apps/desktop/lib/widgets/velora_widgets.dart` | Value-based `context.select` slices in shell/sidebar/topbar/toast host; `reducedMotion` honored in `_AnimatedNavIcon`; `ValueListenableBuilder` replaces full-screen keystroke rebuild | DevTools frame-time profile on host pending. |
| `VEL-016` | 2 | **Fixed & Verified** (unit test) | `apps/desktop/lib/services/api_client.dart`, `apps/desktop/lib/services/audio_service.dart`, `apps/desktop/test/phase2_playback_test.dart` | Streamed `downloadToFile` via `.part` atomic rename (no full-RAM buffering, no `flush: true`), LRU cache (24 entries / 256 MB), cleanup on `dispose()` | — |
| `VEL-029` | 2 | Pending host profiling | — | Needs Windows DevTools timeline during rapid clip switching | Deferred to Windows-host verification. |
| `VEL-011` | 3 | **Fixed** (analyze-verified; host UX pending) | `apps/desktop/lib/services/api_client.dart`, `apps/desktop/lib/screens/developer_hub_screen.dart` | Reads `VELORA_API_KEY` env var at startup; creating a key auto-attaches it to the active session to prevent `auto`-mode lockout | Persistent OS keyring storage & `401` re-entry prompt can be added if needed. |
| `VEL-014` | 3 | **Fixed & Verified** (unit/API test) | `services/api/velora_api/app.py`, `services/api/velora_api/routes/system.py`, `core/velora_core/model_manager/manager.py`, `tests/test_phase3_fixes.py` | PBKDF2 run via `asyncio.to_thread`; 4 s TTL cache on `gpu_info()`; 15 s scan cache on `list_models()`; `/v1/gpu` calls `status()` once | Host GPU latency profiling pending. |
| `VEL-015` | 3 | **Fixed & Verified** (unit + analyze) | `core/velora_core/projects/manager.py`, `apps/desktop/lib/screens/dialogue_studio_screen.dart`, `tests/test_phase3_fixes.py` | Non-cloning fallback for Piper; per-line voice override isolated from character voice; `ctx` wired into `batch_generate`; stale controllers pruned & preview asset cleaned up | Live multi-speaker host generation check pending. |
| `VEL-017` | 3 | **Fixed & Verified** (unit test) | `core/velora_core/audio/ffmpeg.py`, `tests/test_phase3_fixes.py` | Honors `VELORA_FFMPEG`, `VELORA_FFPROBE`, and `VELORA_FFMPEG_BIN` before `shutil.which` | Host FFmpeg override check pending. |
| `VEL-018` | 3 | **Fixed & Verified** (unit test) | `core/velora_core/model_adapters/catalog.py`, `tests/test_phase3_fixes.py` | `voxcpm2` declares `pace_control=False` honestly until pitch-preserving time-stretch is implemented | — |
| `VEL-019` | 3 | **Fixed & Verified** (unit test) | `core/velora_core/generation/service.py`, `tests/test_phase3_fixes.py` | Unsupported inline `[emotion]` / `[emphasis]` cues emit explicit warning strings in `meta.warnings` and API result | — |
| `VEL-020` | 3 | **Fixed & Verified** (unit test) | `core/velora_core/audio/wav.py`, `tests/test_phase3_fixes.py` | Resampling uses unique temp file in OS temp dir (`tempfile.mkstemp`), never inside `generated/` | — |
| `VEL-021` | 3 | **Fixed** (unit + analyze) | `core/velora_core/storage/backup.py`, `core/velora_core/context.py`, `apps/desktop/lib/screens/settings_screen.dart`, `tests/test_phase3_fixes.py` | `BackupManager` uses resolved overridden dirs; Settings sliders draft locally & save on `onChangedEnd`; Models card reads `capabilities.supported_languages` and `download.percent` | Idle-unload background timer, `keep_history` pruning, and `redact_text_in_logs` enforcement remain future enhancements. |
| `VEL-022` | 3 | **Fixed** (analyze-verified) | `apps/desktop/lib/services/api_client.dart`, `apps/desktop/lib/screens/dubbing_studio_screen.dart`, `core/velora_core/dubbing/service.py` | Export `filename` passed through; `Export MP4…` enabled when any segment has audio; `ctx` passed to `generate_segment` in `generate_all()` | Streaming multipart upload & automatic dialogue loudness leveling remain noted limitations. |
| `VEL-023` | 3 | **Fixed & Verified** (unit + analyze) | `apps/desktop/lib/services/api_client.dart`, `apps/desktop/lib/screens/audio_workshop_screen.dart`, `core/velora_core/audio_workshop/workshop.py`, `core/velora_core/generation/service.py`, `services/api/velora_api/routes/workshop.py`, `tests/test_phase3_fixes.py` | `output_format` wired to `workshopStitch`; asset `format` exposed; stereo preserved when `channels=None`; temp export deleted after save/cancel; `silence_threshold_db` parameterized | — |
| `VEL-024` | 3 | **Fixed** (analyze-verified) | `apps/desktop/lib/screens/expression_lab_screen.dart` | Added voice profile dropdown for cloning models; filtered models by `environment_ready == true`; removed dead `Emphasis Weight` callback | — |
| `VEL-026` | 3 | **Fixed & Verified** (unit test) | `core/velora_core/model_manager/manager.py`, `tests/test_phase3_fixes.py` | `_do_download` fetches files via `HfApi().list_repo_files` + `hf_hub_download`, checking `cancel.is_set()` between files | Mid-file abort for single huge weight blob depends on `huggingface_hub` download API. |
| `VEL-025` | 4 | **Fixed** (analyze-verified; live WS test pending host) | `apps/desktop/lib/state/app_state.dart`, `services/api/velora_api/routes/ws.py` | Connects to `/v1/ws` via built-in `dart:io` `WebSocket` with `?api_key=`, handles `status`/`model.download.*`/`job.*` events, reconnect backoff, slow polling fallback; `ws.py` auth verify offloaded with `asyncio.to_thread` | End-to-end live WS job progress check on Windows host pending. |
| `VEL-027` | 4 | **Suspected — Pending Windows-host verification** | `core/velora_core/audio/ffmpeg.py` | Single-pass `loudnorm` tail/duration check requires live FFmpeg | Deferred to Windows-host verification. |
| `VEL-028` | 4 | **Suspected — Pending Windows-host verification** | `core/velora_core/model_adapters/voxcpm.py` | Upstream `voxcpm2.py` `max_len` cap on slow/punctuation-heavy short strings requires live GPU VoxCPM2 test | Deferred to Windows-host verification. |
| `VEL-030` | 4 | **Fixed** (analyze-verified) | `apps/desktop/lib/screens/generate_screen.dart` | Output Dock reads `meta.lufs`, `meta.truncated_warning` (`Check ending` badge), `meta.voice_name`, and real `asset.format` instead of live `_autoMaster` / hardcoded `WAV` | — |
| `VEL-031` | 4 | **Fixed** (analyze-verified) | `apps/desktop/lib/screens/developer_hub_screen.dart`, `apps/desktop/lib/services/api_client.dart` | Removed invalid `"voice": "en_US-lessac-medium"` from Piper cURL snippet; added `TimeoutException` & `http.ClientException` handling to `_multipart`/`_bytes`/`downloadToFile` | — |

### Final Windows Build & Packaged Smoke Test Record (2026-12-30)
- **Checkpoints on `main`:**
  - Phase 1: `5d19c18` — VoxCPM2 seed/cutoff, dubbing crop/overlap, mux `-shortest`, edge trim
  - Phase 2: `8de6ef8` — `AudioService` isolation, stream/timer/controller leaks, resume bug, rebuild storms
  - Phase 3: `2b01947` — Auth key session attach, perf caching, capability/cue parity, dead controls
  - Phase 4: `2f95dd6` — WebSocket events, WS auth offload, output badge & cURL snippet
- **Build:** `flutter build windows --release` (Flutter 3.50.4 / Dart 3.14.4) → **exit 0 in 84.4 s** (`apps/desktop/build/windows/x64/runner/Release/velora_desktop.exe`).
- **Package:** `packaging/collect-windows.ps1` → `dist/VELORA-windows-x64/` with `msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`, `Start-VELORA.ps1`, and `Launch-VELORA.cmd`.
- **Packaged smoke test (isolated temp `VELORA_HOME`):** `api_ready=True`, `api_home_match=True`, `db_exists=True`, `settings_persisted=True`, `ffmpeg_available=False`, `desktop_exited=False`, `desktop_responding=True`, `desktop_title=velora_desktop`, `desktop_ws_mb=154`.
- **Pending Windows-host verification items (kept unverified until user tests):**
  - `VEL-027` — Live FFmpeg single-pass `loudnorm` duration/tail envelope check.
  - `VEL-028` — Live RTX 3060 VoxCPM2 `max_len` cap check on slow/punctuation-heavy short lines.
  - `VEL-029` — Flutter DevTools frame-time profile of `audioplayers_windows` during rapid clip switching.
  - Live FFmpeg `tpad=stop_mode=clone` H.264/AAC MP4 muxing check (`VEL-002`).
  - Live listening check for VoxCPM2 retry/warning (`VEL-004`), soft consonant tails (`VEL-012`), pause/resume (`VEL-010`), Voice Lab recording dialog (`VEL-006`), and WebSocket live progress (`VEL-025`).
  - `test_sdk_against_live_server` (requires `ffmpeg` on `PATH` or `VELORA_FFMPEG_BIN`).

### Real-World Manual Testing Investigation & Fixes (2026-12-30)

Evidence included 3 user-uploaded generated WAV clips reproducing multi-segment speaker drift and inconsistent `Whispering` / `Calm` conditioning on `GenerateScreen`'s default script (`"When silence settles across the observatory dome, [pause 0.4s] every distant harmonic becomes unmistakably clear. Tonight, we listen closer than ever before."`).

| Issue | Severity | Status | Root Cause | Fix & Files Changed | Verification |
| :--- | :---: | :---: | :--- | :--- | :--- |
| `VEL-032` — Model download progress stuck at `0%` in GUI | High / P1 | **Fixed & Unit-Verified** (live download UX pending host) | Two causes: (1) `ModelManager._download_worker()` updated `state["downloaded_bytes"]`/`state["percent"]` in memory but **never emitted `model.download.progress`** or `speed_bps`; (2) `AppState._startPolling()` skipped `api.models()` whenever `_wsConnected == true`, leaving the GUI frozen at the initial `0.0%` event. | `core/velora_core/model_manager/manager.py` emits `model.download.progress` with live `speed_bps` and shallow-copied `state` every 0.5 s. `apps/desktop/lib/state/app_state.dart` tracks `_lastWsDownloadEvent` and keeps polling `api.models()` during downloads if WS progress is stale (≥3 s). | `test_download_worker_emits_progress_events_with_percent_and_speed` PASSED (`percent >= 40.0`, `speed_bps > 0`, `completed` `100.0%`). |
| `VEL-033` — Cannot replay generated audio after completion | High / P1 | **Fixed & Unit-Verified** (live Windows Media Foundation replay pending host) | `AudioService` cleared `playing = false; position = Duration.zero;` on completion while keeping `currentKey` set and tracking no `_completed` / `_playerState`. Re-clicking Play called `toggle()` → `_player.resume()`, which is a silent no-op after EOS/stop on `audioplayers_windows`. | `apps/desktop/lib/services/audio_service.dart` tracks `_completed` & `_playerState`; `playAsset()`, `playVoiceReference()`, and `toggle()` restart playback via `_playFile()` after completion/stop while still calling `resume()` when genuinely paused. | `apps/desktop/test/phase2_playback_test.dart` updated to assert `toggle()` after stop/completion does not invoke `resume()`. |
| `VEL-034` — Different speakers between segments (default voice) | Critical / P0 | **Fixed & Unit-Verified** (live GPU VoxCPM2 listening pending host) | Confirmed in all 3 uploaded WAVs (Clip 3 switched from a high-pitched female voice in Seg 1 to a deep male voice in Seg 2). `parse_cues()` splits on `[pause 0.4s]` into separate `adapter.synthesize()` calls with no shared seed and no speaker anchor, so VoxCPM2 invented a new random speaker per segment. | `core/velora_core/generation/service.py` generates one `session_seed` per request and reuses it across all segments; when `reference_audio` is `None` on a zero-shot cloning model (`len(segments) > 1`), saves Segment 1 as a temp `.anchor-*.wav` and passes it as `reference_audio` to Segments 2..N (cleaned up in `finally`). Records `session_seed` and `speaker_anchored` in metadata. | `test_multi_segment_generation_anchors_speaker_and_shares_seed` PASSED (`seed` identical, Seg 2 anchored to Seg 1 WAV, anchor deleted afterward). |
| `VEL-035` — `Whispering` / `Calm` preset inconsistency across segments & weak/no effect | High / P1 | **Superseded / Fully Verified in `VEL-036`** | Initial fix (`e4724a2`) simplified prompts, deduplicated keywords, added space after `)`, and boosted `cfg_value` `2.0 → 2.5/2.2`. Follow-up real-world testing showed hidden `cfg_value` bumps did **not** solve Segment 1 → Segment 2 drift; replaced by `VEL-036` continuation mode. | `core/velora_core/expression/presets.py`, `core/velora_core/model_adapters/voxcpm.py` | See `VEL-036` live GPU acoustic + listening verification below. |

### Follow-Up VoxCPM2 Expression Consistency Investigation & Fix (`VEL-036`, 2026-12-30)

Evidence included 5 user-uploaded audio files (conversational Hindi MP3 reference + 4 exported WAVs) reproducing:
1. Whispering without reference audio: Seg 1 genuinely whispered (`voiced=0.12`, `HNR=-12.3 to -16.7 dB`), Seg 2 dropped to modal spoken voice (`voiced=0.68–0.82`, `HNR=+1.9 to +2.6 dB`) — reproduced twice.
2. Whispering with Hindi reference audio: Seg 1 loud/unwhispered modal voice (`voiced=0.94`, `HNR=+2.8 dB`), Seg 2 noticeably more hushed (`RMS -15.1 → -17.1 dB`, `tilt +30.0 → +23.9 dB`).
3. Calm without reference audio: `15.62 s` (consistent with DB runs `15.62–16.35 s` vs. `9.9–12.8 s` for other presets), deep narrow-pitch delivery (`f0=99.7 ± 13.1 Hz`, `HNR=+5.1 dB`).

Controlled RTX 3060 experiment matrix (`A`–`I`, 16 clips) isolated the true root cause:
- **Both `A` (ref-only anchor, `cfg=2.2→2.5`) and `B` (ref-only anchor, `cfg=2.0→2.0`) lost whispering in Seg 2** (`voiced 0.19→0.82`, `0.21→0.78`), proving the hidden `cfg_value` bump was **not** the primary cause.
- The real cause was **`VEL-034` anchoring Seg 2 via `reference_wav_path` (isolated timbre-only mode)**, which restarts generation from scratch and drops Segment 1's unvoiced breathy whisper phonation.
- **`C` (continuation mode: `prompt_wav_path=seg1, prompt_text=seg1_text`, no `(control)` prefix on Seg 2 per upstream `voxcpm/cli.py:122`)** preserved Segment 1's whisper seamlessly (`voiced 0.21→0.15`, `HNR -16.4→-15.5 dB`).
- **`F` (combined `ref_continuation` mode: `reference_wav_path=user_ref` + `prompt_wav_path=seg1` + `prompt_text=seg1_text`)** stayed consistently whispered even with the noisy conversational Hindi MP3 reference (`voiced 0.27→0.22`, `HNR -18.4→-19.7 dB`), whereas split ref-only **`E`** reproduced the mismatch (`voiced 0.94→0.83`).
- **`I1`–`I4` (Calm vs. Neutral, identical `session_seed=789470390`):** Current Calm (`"calm, soft, slow, unhurried voice"`, `I2`: `11.84 s`, `f0=98.6±13.6 Hz`, `HNR=+2.8 dB`) is genuinely calmer than Neutral (`I1`: `10.40 s`, `f0=137.8±29.5 Hz`, `HNR=-1.8 dB`) — not merely slower. Removing `"slow"` (`I3`: `9.44 s`, `f0_std=22.4 Hz`, `HNR=-5.5 dB`) objectively sounded more hurried and less calm, so the Calm prompt was kept intact.
- **Clean English reference control (`H`/`H2`):** Even with a crisp studio English reference, `cfg=2.0` and `cfg=2.5` in ref-only mode produced soft spoken edges rather than deep ASMR whispers, confirming the hidden `cfg_value` bump (`2.0→2.5/2.2`) should be removed rather than blindly increased.

| Issue | Status | Root Cause | Files Changed | Post-Fix Live GPU Verification (Acoustic + Listened) | Remaining Limitations |
| :--- | :---: | :--- | :--- | :--- | :--- |
| `VEL-036` — Seg 2 loses whisper/calm style under ref-only speaker anchoring | **Fixed & Verified** (unit + live GPU + listened) | `VEL-034` passed Segment 1 as `reference_wav_path` (timbre-only isolation) and `voxcpm.py` silently bumped `cfg_value` `2.0→2.5/2.2`. Switching to `prompt_wav_path` + `prompt_text` continuation (no-ref) and combined `ref_continuation` (with user ref), omitting `(control)` prefix on Seg 2+ when emotion is unchanged, and respecting `cfg_value` directly eliminates Seg 1→Seg 2 drift. Inline emotion changes still fall back to timbre-only `reference_audio` so new emotion cues take effect. | `core/velora_core/model_adapters/base.py`, `core/velora_core/model_adapters/voxcpm.py`, `core/velora_core/generation/service.py`, `tests/test_real_world_fixes.py` | **Tests:** `test_real_world_fixes.py` 5/5 passed; `test_audio_integrity.py` + `test_voxcpm_adapter.py` + `test_phase3_fixes.py` 22/22 passed (27/27 total). **Live GPU + direct listening (`verify_fix.py`):** `1_whisper_noref_seed1` (`continuation`): `voiced 0.11→0.13`, `HNR -14.8→-12.7 dB` — seamless whisper; `2_whisper_noref_seed2` (`continuation`): `voiced 0.00→0.00`, `HNR -18.7→-14.8 dB` — seamless whisper; `3_whisper_withref_seed1` (`ref_continuation`): `voiced 0.10→0.23`, `HNR -15.8→-16.8 dB` — consistent whispered reference speaker; `4_calm_noref_seed1` (`continuation`): `f0 93.8±16.5 → 84.3±14.0 Hz`, `HNR +3.8→+1.9 dB` — calm grounded delivery throughout. | Per upstream VoxCPM2 docs, style conditioning on **Segment 1** alongside neutral reference audio remains probabilistic diffusion sampling (occasional regeneration of 1–2 takes may still be needed if Segment 1 itself does not enter the desired style); once Segment 1 matches, `ref_continuation` preserves it across all subsequent segments. |

### Inline Expression & Pause Generation Failures (`VEL-037`, 2026-12-30)

Evidence included 6 user-uploaded WAV files mapped 1-to-1 against `%LOCALAPPDATA%\VELORA\database\velora.db`:
- `7.98 s` (`asset_d1cf1a48394f4e00`, plain 4-line script, **no brackets**): Clean natural speech (`attempts=1`).
- `6.46 s` (`asset_7ac8c687af7b4dc4`, `[excited]` script, `elapsed=130.33 s`, `attempts=6`): Skipped line 1, began at `"But there's something I need to tell you."`.
- `13.52 s` (`asset_8eb6f929e151444b`, `[soft]` script with ref, `attempts=5`): ~3 s of laughing/gasping distortion at start.
- `15.88 s` (`asset_8668769d64544e17`, `[excited]` script, `attempts=7`, `truncated_warning=True`): ~3.5 s of buzzing distortion at start (abrupt-end retries at `18:25:54–18:26:13`).
- `23.89 s` (`asset_5b5577b3b6dd4be6`, `[excited]` script, `attempts=5`): ~15 s of high-pitched screaming/crying at start.
- `26.82 s` (`asset_8b3e6e81e6474abc`, `[soft]` script, `attempts=5`): ~12 s of roaring distortion at start.

| Issue | Status | Root Cause | Files Changed | Fix & Tests | Actual GPU Verification (Listened) | Remaining Limitations |
| :--- | :---: | :--- | :--- | :--- | :--- | :--- |
| `VEL-037` — Severe distortion, roaring/screaming, and skipped lines with inline `[cue]` tags | **Fixed & Verified** (unit + Flutter + live GPU + listened) | Two compounding bugs in `core/velora_core/generation/service.py`: (1) `parse_cues()` only recognized the 9 `EMOTION_CUES` presets, so unsupported single-word tags (`[excited]`, `[soft]`) fell through to `add_text(match.group(0))`, spawning a standalone segment containing only `"[excited]"` or `"[soft]"` with `emotion_override=None` (sent to VoxCPM2 as `"(calm, soft, slow, unhurried voice) [excited]"`). With zero spoken words, VoxCPM2 randomly hallucinated screaming, roaring, laughing, buzzing, or degenerate silence/blips; mid-sentence unknown tags also shattered sentences into 3 segments. (2) `GenerationService.synthesize()` blindly saved `seg[0]` as `anchor_path` even when `truncated_warning=True` or degenerate, poisoning `continuation`/`ref_continuation` (`prompt_text="[excited] "`) and `reference` anchoring for every remaining segment. **Reproduced bit-for-bit** on seed `2048365482` (`seg_0.wav` = 3.84 s buzzing distortion, `trunc=True`, `attempts=3`). | `core/velora_core/generation/service.py`, `apps/desktop/lib/screens/generate_screen.dart`, `tests/test_real_world_fixes.py` | **Fix:** Derived `EMOTION_CUES` from `EMOTIONS_BY_ID`. Rewrote `parse_cues()` with buffered prose flushing: single-word unsupported directive cues (`^[a-z][a-z_-]*$`) are stripped from TTS text and reported via `warnings` listing supported cues (never standalone segments, never silent); scripts containing only unsupported cues raise `ValidationError` naming them; malformed pause tags (e.g. `[pause 300]`) stay inline inside their sentence with a warning. Added `_is_valid_anchor()` (requires `not truncated`, alphanumeric text, `>=0.25 s`, `>-50 dBFS`) so broken segments never poison subsequent segments. `generate_screen.dart` displays `warnings` via an existing warning toast. **Tests:** Python **34/34 passed** (`test_real_world_fixes.py` 8/8, `test_dialogue_workshop_units.py` 4/4 w/ FFmpeg, `test_audio_integrity.py` 6/6, `test_voxcpm_adapter.py` 7/7, `test_phase3_fixes.py` 9/9); Flutter `analyze --no-fatal-infos` **0 errors, 0 warnings** (46 info lints); `flutter test` **5/5 passed**. | **`1_excited_fixed_noref.wav`** (same seed `2048365482`, `11.54 s`, `attempts=1` on all 4 segments, `trunc=False`): clean speech, exact pauses (1 s / 0.5 s / 1 s), distinct calm→whisper→angry→sad transitions, `[excited]` warning emitted. **`2_soft_fixed_withref.wav`** (same seed `224528623`, Hindi ref, `10.05 s`, `attempts=1` on all 4 segments, `trunc=False`): clean Hindi male ref locked across all 4 lines with distinct whisper→angry→sad transitions, `[soft]` warning emitted. **`3_vel036_whisper_noref_regression.wav`** (`13.61 s`, `anchor_mode=continuation`, `attempts=1`, `warnings=None`): `VEL-036` seamless whisper fully preserved. | Only the 9 built-in emotion presets (`neutral`, `happy`, `sad`, `angry`, `calm`, `whispering`, `fearful`, `dramatic`, `sarcastic`), `[pause <n>s\|ms]`, `[breath]`, and `[emphasis]` are supported. Unsupported cues (like `[excited]`, `[soft]`, `[laughs]`) are intentionally stripped with a warning rather than synthesized. Note: desktop `dist/VELORA-windows-x64/` was not rebuilt for the 10-line warning toast in `generate_screen.dart` (backend fix takes effect immediately in the dev launcher). |

### Live Host Verification Record (2026-12-30, post-FFmpeg install)
- **FFmpeg / FFprobe installed via `winget`:** `Gyan.FFmpeg` v9.1 at `C:\Users\alfa\AppData\Local\Microsoft\WinGet\Links\ffmpeg.exe` & `ffprobe.exe` (verified in a fresh PowerShell session with updated `PATH`).
- **Complete Python test suite (`pytest` with FFmpeg 9.1 on `PATH`):** **54 passed, 0 failed in 59.85 s** (all 13 previously FFmpeg-blocked tests passed with zero code changes needed).
- **Live `VEL-002` (`ffmpeg.mux_video` `tpad=stop_mode=clone` + `mov_text` subtitles):** **Verified live** — 2.0 s H.264 video muxed with 2.45 s WAV + SRT produced `video_dur=2.440 s`, `audio_dur=2.450 s`, `subtitle=True`, `tail_2.08_2.38_rms=0.3182` (full trailing tone preserved past 2.0 s).
- **Live `VEL-027` (single-pass `ffmpeg.loudnorm` tail & duration check):** **Cleared / Not a bug** — `1.0 s -> 1.0000 s (delta=+0.00 ms, rel_shift=-0.00 dB)`, `3.0 s -> 3.0000 s (delta=+0.00 ms, rel_shift=-0.00 dB)`, `10.0 s -> 10.0000 s (delta=+0.00 ms, rel_shift=+0.04 dB)`.
- **Live `VEL-025` (real TCP `/v1/ws` WebSocket):** **Verified live** — received initial `status` event (`loaded_model_id`, `gpu`, `active_jobs`) and live pushed `job.progress` event over TCP.
- **Live launcher FFmpeg integration:** `Start-VELORA.ps1` printed `FFmpeg detected: C:\Users\alfa\AppData\Local\Microsoft\WinGet\Links` and `/v1/status` reported `ffmpeg_available=True`.
- **Remaining unverified interactive / GPU host checks:**
  - `VEL-028` — Live RTX 3060 VoxCPM2 `max_len` cap on slow/punctuation-heavy short strings.
  - `VEL-029` — Flutter DevTools frame-time profile of `audioplayers_windows` during rapid clip switching.
  - Interactive GUI / listening checks: VoxCPM2 seed + abrupt-end retry (`VEL-003`, `VEL-004`), soft consonant tails (`VEL-012`), live pause/resume (`VEL-010`), Voice Lab recording dialog 15 s soak test (`VEL-006`), Dubbing Studio cursor persistence (`VEL-007`), and clean Windows 11 PC test without this repository.

### Final Packaging & Repository Verification Record (2026-12-30)
- **Git tracking fixed:** Changed `.gitignore:37-71` unanchored rules `data/`, `storage/`, `models/`, `backups/` to anchored `/data/`, `/storage/`, `/models/`, `/backups/` so `core/velora_core/storage/` (`__init__.py`, `backup.py`, `db.py`, `paths.py`) is properly tracked in Git without tracking runtime user folders.
- **Portability verdict (honest):** `dist/VELORA-windows-x64/` is **NOT a standalone frozen backend package**. It contains the Flutter Windows desktop client, Visual C++ 2022 CRT DLLs, hardened launcher scripts (`Launch-VELORA.cmd`, `Start-VELORA.ps1`), `README-WINDOWS.txt`, and license notices (`LICENSE`, `NOTICE`, `THIRD_PARTY_LICENSES.md`, `MODEL_LICENSES.md`). It does **not** bundle Python, PyTorch, VoxCPM2, Piper, FFmpeg, or model weights (`PyInstaller` is not installed in `.venv`). It requires either launching inside this repo (explicitly announced dev `.venv` fallback), installing `velora-api` on `PATH` (`pip install -e .`), or supplying `-BackendExe` / a future `backend\velora-api.exe` sidecar.
- **Spaces-in-path & lifecycle verification (`Start-VELORA.ps1` copied outside repo to `%TEMP%\VELORA Space Test ...\App Dir`):**
  - `test1_missing_backend_exit=1`, `test1_has_actionable_msg=True`
  - `test2_ffmpeg_warn=True`, `test2_health_ok=True`, `test2_models_override_set=True`
  - `test3_waveform_persisted_after_restart=True`, `test3_models_persisted_after_restart=True`
  - `test4_cleanup_before=0_after=0` (clean backend shutdown, zero orphaned processes)
- **Final Flutter suite:** `flutter analyze --no-fatal-infos` → **0 errors, 0 warnings** (42 info-level lints); `flutter test` → **4 / 4 passed**.

---

### Phase 1 Test Run Record (2026-12-30)
- `pytest tests/test_audio_integrity.py tests/test_voxcpm_adapter.py -v` → **13 passed in 0.64 s**
- `pytest tests/test_auth.py -v` (run in earlier combined batch) → **3 passed** (16/16 total logic tests passed after fixing test fixture column `idx` → `position`)
- Note: `_seed_torch` in `voxcpm.py` was tightened to inspect `sys.modules.get("torch")` so it never triggers an unnecessary heavy `import torch` when VoxCPM2 isn't loaded.

---

*Initial audit completed strictly read-only. Phase 1 fixes applied on top of `6d9a676`; existing user data and `.local/` files untouched.*
