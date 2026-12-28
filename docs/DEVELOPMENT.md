# Development

## Setup

```bash
python -m venv .venv
source .venv/Scripts/activate
pip install -e ".[piper,dev]"
export PATH="/d/flutter-sdk/flutter/bin:$PATH"   # or your Flutter path
```

Python 3.11+ is supported; 3.13.5 was used for development. FFmpeg must be on
`PATH`.

## Project commands

| Task | Command |
| --- | --- |
| Run API | `velora-api` or `./.venv/Scripts/python -m velora_api` |
| Smoke test (real Piper) | `./.venv/Scripts/python scripts/smoke_test.py` |
| Python tests | `./.venv/Scripts/python -m pytest -q` |
| Flutter analyze | `cd apps/desktop && flutter analyze` |
| Flutter tests | `cd apps/desktop && flutter test` |
| CLI | `velora status` |
| MCP server | `velora-mcp` |

The full pytest suite takes about two minutes (32 tests, 118 s on the dev
machine; the Piper generation tests add about 45 s). The Piper tests copy the voice from
`.smoke-home/models/piper-en-us-lessac-medium` into a temporary home. Set
`VELORA_TEST_PIPER_MODEL_DIR` to point at another folder. If the files are absent,
those tests are skipped, not failed.

## Tests

`tests/` uses pytest with `pytest-asyncio`. Fixtures in `conftest.py` create a
temporary `VELORA_HOME` per test, generate small WAV files, start a live uvicorn
server in a thread, and wait for jobs over HTTP.

| File | Covers |
| --- | --- |
| `test_api_core.py` | Health, status, settings, storage, backups, models, validation errors |
| `test_auth.py` | `auto`, `required`, `off` modes, key create/revoke, bootstrap |
| `test_voices_workshop.py` | Voice import, clone, validation, preview, workshop processing, stitch, batch |
| `test_dialogue_workshop_units.py` | Cue parsing, project/scene/character/line flow, batch generation |
| `test_dubbing.py` | Import, extract, preview path, transcribe with missing tool, manual segments, voices, mix, subtitles, export rules |
| `test_integrations.py` | Python SDK, CLI as a subprocess, MCP over stdio |
| `test_piper_generation.py` | Real Piper load, generate, CLI generate, pause cue measurement, dubbing generation with the default voice |

Test notes:

- Dubbing tests use WAV imports. No video fixture is committed. The end-to-end
  video run (faster-whisper `small`, extract, generate, mix, MP4 export) was done
  by hand on an 8.17 s MP4; see `PROGRESS.md` and `docs/DUBBING_GUIDE.md`.
- VoxCPM2 and faster-whisper are not needed for the tests; the suite does not
  load their weights. Working caches and scripts used during development live in
  `.local/`, which is ignored by git.
- Export before generation returns an honest `audio_processing_error`.
- `DELETE /v1/logs` is itself logged after it runs.

## Flutter app

```bash
cd apps/desktop
flutter pub get
flutter analyze
flutter test
```

Layout:

- `lib/screens/` — one file per screen, plus `launch_intro.dart` and `shell.dart`.
- `lib/services/api_client.dart` — all HTTP and WebSocket calls, with `ApiException`.
- `lib/services/audio_service.dart` — playback.
- `lib/state/app_state.dart` — shared app state.
- `lib/theme/velora.dart` — colors, text styles, surfaces from `design/`.
- `lib/widgets/velora_widgets.dart` — shared widgets.
- `lib/utils/format.dart` — time, size, date and progress formatting.

Design source: `design/README.md` and `design/ui_design.md`. The HTML prototypes
are reference only and are not loaded by the app.

## Adding a model

1. Add an entry in `core/velora_core/model_adapters/catalog.py` with honest
   `ModelCapabilities`.
2. Add an adapter module that implements `load`, `unload`, `synthesize` and
   `environment()` (ready or not, and why).
3. Register the adapter in the model manager factory.
4. Add the package to an optional dependency group in `pyproject.toml`.
5. Update `MODEL_LICENSES.md` and `docs/MODEL_GUIDE.md`.

Never report a capability that the engine does not implement. The generation
service rejects unsupported controls with `capability_error`.

## Adding an API route

1. Add the handler in `services/api/velora_api/routes/`.
2. Add request models in `schemas.py`.
3. Raise engine errors (`NotFoundError`, `ValidationError`, ...) from
   `velora_core.errors`; the app maps them to status codes.
4. Add a test in `tests/`.
5. Update `docs/API.md`.

## Git rules

- Never commit `.venv/`, `.smoke-home/`, weights (`.onnx`, `.pt`, `.safetensors`),
  user media (`.wav`, `.mp4`, ...), the database (`.db`), logs or secrets.
- `.gitignore` covers these. Check `git status` before each commit.
- `.env` files are not used; configuration is through `VELORA_*` environment
  variables and the settings table.

## Code style

- Python: type hints, small modules, docstrings on public functions. Engine code
  in `core/` must not import `fastapi` or `velora_api`.
- Dart: `flutter analyze` should report no errors or warnings. In 0.1.0 it
  reports 42 info-level lints (mostly the Flutter 3.50 `material.dart`
  deprecation notice), which makes the command exit with code 1.
- Errors: use the structured error classes, not bare exceptions in routes.
- No fake UI: a control that has no backend effect must show an unavailable state.
