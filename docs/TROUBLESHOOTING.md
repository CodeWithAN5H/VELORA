# Troubleshooting

## The CLI or SDK says it cannot reach VELORA

Message: `Cannot reach VELORA at http://127.0.0.1:8765`.

- Start the server: `velora-api` or `velora serve`.
- Check `curl http://127.0.0.1:8765/v1/health`.
- If the server uses another port, set `VELORA_API_URL` or pass `--url`.
- Check that a firewall or proxy does not block `127.0.0.1`.

## HTTP 401 `auth_error`

A key is required. In `auto` mode this starts after the first active key exists;
in `required` mode it is always on.

- Send the key as `X-API-Key: vlr_...` or `Authorization: Bearer vlr_...`.
- CLI: `--api-key` or `VELORA_API_KEY`.
- Create a key in **Developer Hub**.
- In `required` mode with no key yet, a localhost client can create the first key
  with `POST /v1/keys` or `velora keys create --name "first"`. This only works
  while no active key exists.

## HTTP 422 `validation_error`

The request body or parameters are wrong. The response `details.errors` lists
the fields. Common causes:

- `intensity` outside 0–1 or `pace` outside 0.5–2.0.
- Empty `text` in a generation request.
- Missing `model_id` for `POST /v1/models/load`.
- Wrong content type: file uploads must be `multipart/form-data`.

## HTTP 422 `capability_error`

The selected model does not support a control you asked for. For example, Piper
has no emotion control and no zero-shot cloning.

- Check the model's `capabilities` in `GET /v1/models`.
- Use `GET /v1/expression/controls?model_id=...` to see what is available.
- Remove the control, or switch to a model that supports it (VoxCPM2 after you
  install it).

## HTTP 409 `model_not_installed`

The model is in the catalog but its weights are not on disk.

```bash
velora models download piper-en-us-lessac-medium --wait
```

## HTTP 503 `engine_unavailable`

The adapter cannot run in this environment. The error `message` and `hint` say why.

| Cause | Fix |
| --- | --- |
| `piper-tts` not installed | `pip install -e ".[piper]"` |
| `voxcpm` or `torch` not installed | Install a CUDA build of PyTorch (for example `torch==2.9.1+cu128` from the PyTorch cu128 index) and then `pip install voxcpm` |
| CUDA not available for VoxCPM2 | Run on CPU if the adapter allows it, or fix the GPU driver |
| Out of GPU memory | Close other GPU apps, unload the current model, or use a smaller model |
| Maya on Windows | Maya 2 Native requires Linux. Use VoxCPM2 or Piper on Windows |

## VoxCPM2 load crashes or takes a long time

- On Windows with torch 2.9.1 + safetensors 0.8.0, the default mmap load of
  `model.safetensors` crashed with an access violation inside safetensors. The
  VELORA adapter now loads the file with the safetensors `pread` backend and
  calls the model with `optimize=False`. Keep that patch if you upgrade.
- Expect a slow first load: about 104 s on the dev machine (RTX 3060, 16 GB RAM)
  because the 4.62 GB checkpoint is read from disk and moved to CUDA. Close other
  large apps if RAM is low.
- `torchcodec 1.0.0` (pulled in by `voxcpm`) fails to import its DLL with torch
  2.9.1. VoxCPM2 generation does not use it; the error is harmless unless another
  feature imports torchcodec.
- The first generation after load is slower (warm-up). On the dev machine a
  4-second line took 29.9 s first, then 7.2 s and 18.3 s for later lines.

## faster-whisper transcription fails to open the audio file

Older code passed the file path straight to faster-whisper, which used PyAV.
With newer PyAV wheels this raised `TypeError: open() got an unexpected keyword
argument 'metadata_errors'`. The VELORA adapter now decodes the extracted WAV
itself and passes a float32 numpy array to the model. Update to this build if
model loading fails with that error.

## Dubbing generation ignores my voice profile

Piper and other non-cloning models cannot clone a voice. The segment is still
generated with the model's default voice, and the timing record contains
`voice_applied: false` and a `voice_note` that explains why. Use VoxCPM2 for
cloning. On a cloning model, a segment with no `voice_id` returns a
`validation_error` with a hint.

## Generation fails with `audio_processing_error`

Usually FFmpeg is missing or cannot read the file.

- Run `ffmpeg -version`. If it fails, install FFmpeg or set `VELORA_FFMPEG`.
- Check the API log for the FFmpeg stderr line.
- The same error appears if you export a dubbing job before generating any
  segment. Generate at least one segment first.

## Piper voice sounds clipped or wrong length

- Keep `auto_master` on for loudness normalization, or turn it off to keep the
  raw level.
- Text cue `[pause 300]` (no unit) stays as literal text. Use `[pause 300ms]` or
  `[pause 0.3s]`.
- Each paragraph line is a segment. The gap after a segment is the preset pause
  unless a pause cue follows it. The last segment never gets a trailing gap.

## The desktop app cannot connect

- Start the API first: `velora-api`.
- The app uses `VELORA_API_URL`, default `http://127.0.0.1:8765`.
- If keys are active, open **Developer Hub** and set the key, or clear keys from
  the API before connecting the app.
- If the API server status is red in the app, read the error shown in **Developer
  Hub → Server** and the API log.

## `flutter build windows` fails

Error about Visual Studio or CMake means the C++ build tools are missing. Install
Visual Studio Build Tools with "Desktop development with C++" (the dev machine
installed Build Tools 2022 17.14.47 to `D:\VS2022BuildTools` with
`vs_BuildTools.exe --quiet --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --installPath D:\VS2022BuildTools`).
The release build then succeeded in about 10.5 minutes. `flutter analyze` and
`flutter test` do not need the C++ tools.

## `flutter analyze` exits with code 1

In 0.1.0 it shows 42 info-level lints and no errors or warnings. Most are a
Flutter 3.50 notice that `package:flutter/material.dart` is deprecated in favor of
`package:material_ui/material_ui.dart`, plus minor style hints. Info-level lints
do not block a build. Fix or ignore them as you prefer.

## Flutter tests fail on a fresh machine

Run `flutter pub get` in `apps/desktop` first. Tests do not need a running API or
a model.

## Python tests fail

- Use the venv: `./.venv/Scripts/python -m pytest -q`.
- Piper tests are skipped when `.smoke-home/models/piper-en-us-lessac-medium`
  does not exist. To provide the voice from elsewhere, set
  `VELORA_TEST_PIPER_MODEL_DIR` to its folder.
- On Windows, `WinError 32` means a file is still open. Restart the API server
  before running tests, and make sure no other VELORA process uses the test home
  folders.

## Model download fails or stalls

- Check your internet connection and that Hugging Face is reachable.
- Retry: `velora models download <id> --wait`.
- Cancel with `POST /v1/models/download/<id>/cancel`.
- A failed download leaves a partial state; VELORA reports the error and does not
  mark the model installed. Delete and download again if needed.
- If you sit behind a proxy, set the usual `HTTPS_PROXY` variable for the
  process that runs the API.

## Voice profile says `needs_review`

The quality check found a problem: too short, too long, low signal, clipping or
silence. Read `validation_message`. Use a clean 10–30 second recording with one
speaker and little noise. The profile is still created; fix the clip and import
it again for best results.

## Backup restore did not change the data

Restore replaces the database file. The running server keeps its open
connection; restart `velora-api` after a restore. Restore first creates a
`pre-restore` backup, so you can go back with the same restore command.

## Where are the logs?

- API request logs: `GET /v1/logs`, or **Developer Hub → Request logs**.
- Server log output: the terminal that runs `velora-api`.
- Log files folder: `<storage root>/logs` (default `%LOCALAPPDATA%\VELORA\logs`).

## Reset to a clean state

Stop VELORA, then delete the storage root (default `%LOCALAPPDATA%\VELORA`), or
set `VELORA_HOME` to a new empty folder. You lose voices, projects, models and
generated audio. Make a backup first if you need them.
