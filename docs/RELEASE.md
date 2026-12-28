# Release Guide

This file describes how to build and publish VELORA 0.1.0 and what was and was
not verified on the development machine.

## What is ready

- Python engine, API, SDK, CLI and MCP server: installable with `pip install -e .`.
- Tests: pytest suite passes on the development machine (see `PROGRESS.md`).
- Flutter desktop app: `flutter analyze` reports 0 errors and 0 warnings (42
  info-level lints, exit code 1) and `flutter test` passes 2 tests.
- **Windows release build:** Visual Studio Build Tools 2022 (17.14.47) were
  installed on the dev machine at `D:\VS2022BuildTools`, and
  `flutter build windows --release` succeeded (635.5 s).
  Output: `apps\desktop\build\windows\x64\runner\Release\` (about 32 MB).
  Launch check: started with `velora-api` on `127.0.0.1:8765`, stayed
  responsive with a window titled `velora_desktop` (working set 123.5 MB),
  API health `ok`, closed cleanly.
- **VoxCPM2 on CUDA:** installed and verified through the engine on the
  RTX 3060: load 104.3 s, about 4.95 GB torch-allocated VRAM, basic speech,
  emotion/style controls, zero-shot cloning and unload (timings in
  `PROGRESS.md`).
- **Dubbing with faster-whisper:** verified end to end on an 8.17 s MP4:
  transcribe, generate with Piper, mix, subtitles and MP4 export (h264 + AAC +
  mov_text).
- License and notice files: `LICENSE`, `NOTICE`, `THIRD_PARTY_LICENSES.md`,
  `MODEL_LICENSES.md`.
- Docs in `docs/` and `PROGRESS.md`.

## What is not verified yet

- **Windows installer.** No installer script exists in `packaging/` yet. A
  future setup can bundle the Flutter release folder, the Python sidecar
  (`velora-api`), an embedded Python or a PyInstaller build, and this repo's
  `LICENSE`, `NOTICE` and license files. Do not bundle model weights unless
  their licenses allow it; the current model licenses do not clearly permit
  redistribution, so the installer must download weights on demand.
- **Desktop UI live run.** The final release build was checked on a live window:
  intro, all 8 screens, Developer Hub tabs, Settings tabs, Generate Speech with
  Piper, Expression Lab A/B on Piper, and the Dubbing Studio generate flow with
  VoxCPM2 (import, transcribe, voice assign, manual translate, generate all:
  3 of 3 segments, voice applied, drift −0.495/−0.239/−0.081 s). Dialogue
  Studio forms, dubbing export and playback, workshop processing, Voice Lab
  import, model download, backup/restore and API key actions were not clicked
  in the UI.
- **Clean-machine check.** Windows Sandbox and WSL are not installed on the dev
  machine, so a real clean Windows 11 test was not possible. A simulated clean
  launch worked: fresh copy of the Release folder in a new folder, fresh empty
  home, API on a separate port. The Release folder now includes the Visual C++
  runtime DLLs `MSVCP140.dll`, `VCRUNTIME140.dll` and `VCRUNTIME140_1.dll` next
  to `velora_desktop.exe` (unmodified copies from Visual Studio Build Tools,
  allowed by the Visual Studio 2022 license terms; see `packaging/README.md`),
  and `packaging/collect-windows.ps1` collects them into one folder. Run the
  build on a real clean Windows 11 machine before you publish.
- **Remaining tools and engines.** Maya 2 Native (Linux only), pyannote
  diarization, Argos Translate, a local LLM translator and Demucs were not
  installed or tested.

## Versioning

- Version is set in `pyproject.toml` (`version = "0.1.0"`), in
  `core/velora_core/config.py` (`APP_VERSION`), in
  `apps/desktop/pubspec.yaml`, and in `integrations/mcp/velora_mcp/server.py`
  (`SERVER_INFO`). Update all of them together.
- Record user-visible changes in `CHANGELOG.md` under the new version and date.
- The API is versioned in the path (`/v1`).

## Release checklist

1. Run the Python tests and the smoke test:

   ```bash
   ./.venv/Scripts/python -m pytest -q
   ./.venv/Scripts/python scripts/smoke_test.py --no-download
   ```

2. Run Flutter checks:

   ```bash
   cd apps/desktop
   flutter analyze
   flutter test
   ```

3. Do a manual desktop pass on a Windows machine with build tools: launch intro,
   each screen, a real generation, a backup and restore, a storage override.
4. Run a manual API pass: auth modes, model download, dubbing import with a real
   video, export.
5. Check that `git status` shows no weights, media, databases, `.env` or secrets.
6. Update `CHANGELOG.md`, `PROGRESS.md` and the version fields.
7. Commit on `main` or a release branch.

   ```bash
   git add -A
   git status
   git commit -m "Release 0.1.0"
   ```

8. Create an annotated tag and push only when you decide to publish:

   ```bash
   git tag -a v0.1.0 -m "VELORA 0.1.0"
   git push origin main
   git push origin v0.1.0
   ```

9. On GitHub, create a Release for the tag. Attach:
   - the Windows desktop build (zip or installer) if it was built and tested;
   - links to the source and the model sources;
   - `CHANGELOG.md` text in the body;
   - a short note on the setup steps and the known limitations.

## Runtime dependencies for a release

Option A — source release (verified path):

- Python 3.11+ (tested 3.13.5), `pip install velora` from the repo.
- FFmpeg on `PATH`.
- `piper-tts` for the voice engine.
- Flutter release build for the desktop app.

Option B — bundled Windows app (not built yet):

- Flutter release folder `apps\desktop\build\windows\x64\runner\Release\`.
- A Python sidecar for `velora-api`, started by the app or by a shortcut.
- FFmpeg binaries placed next to the app and referenced with `VELORA_FFMPEG`
  and `VELORA_FFPROBE`.
- Setup docs and license notices copied next to the app.

The app expects the API at `http://127.0.0.1:8765`; set `VELORA_API_URL` for a
different address.

## Model weights and the installer

Do not bundle weights in the installer or release assets unless the upstream
license clearly allows redistribution. In this build the installer would offer
the first-run download instead:

```bash
velora models download piper-en-us-lessac-medium --wait
```

## Publishing notes

- No weights, recordings, generated audio, databases or API keys go into the
  release assets.
- Keep the repository's `LICENSE`, `NOTICE`, `THIRD_PARTY_LICENSES.md` and
  `MODEL_LICENSES.md` in source releases.
- The GitHub repository is `https://github.com/CodeWithAN5H/VELORA`.
- Pushing and publishing need explicit approval before you run them.
