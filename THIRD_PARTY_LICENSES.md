# Third-Party Licenses

VELORA uses the following third-party software at build time or at runtime.
Versions below are the ones verified on the development machine (December 2026).
Always check the license file shipped with each package for the binding terms.

## Python dependencies (engine, API, SDK, CLI, MCP)

| Package | Verified version | License | Used for |
| --- | --- | --- | --- |
| FastAPI | 0.169.1 | MIT | REST API framework |
| Starlette | 1.11.2 | BSD-3-Clause | ASGI toolkit under FastAPI |
| Uvicorn | 0.58.0 | BSD-3-Clause | Local ASGI server |
| websockets | 17.4 | BSD-3-Clause | WebSocket transport (Uvicorn standard extra) |
| Pydantic | 2.14.4 | MIT | Request/response validation |
| pydantic-settings | 2.16.4 | MIT | Environment configuration |
| python-multipart | 0.0.37 | Apache-2.0 | File upload forms |
| HTTPX | 0.29.0 | BSD-3-Clause | HTTP client (SDK, model downloads, tests) |
| NumPy | 2.5.5 | BSD-3-Clause | Audio arrays and DSP |
| soundfile | 0.14.0 | BSD-3-Clause | WAV/FLAC/OGG read/write (bundles libsndfile, LGPL-2.1) |
| piper-tts | 1.9.2 | MIT | Baseline neural TTS engine (optional extra `piper`) |
| onnxruntime | 1.32.0 | MIT | Inference runtime used by Piper (optional) |
| pytest | 9.2.0 | MIT | Test runner (dev only) |
| pytest-asyncio | 1.5.0 | Apache-2.0 | Async tests (dev only) |

Optional extras declared in `pyproject.toml` but **not installed or verified** on
this machine:

| Package | Extra | License (upstream) | Status |
| --- | --- | --- | --- |
| voxcpm, torch, torchaudio | `voxcpm` | Apache-2.0 / BSD-3-Clause | VoxCPM2 verified on CUDA (torch 2.9.1+cu128, voxcpm 2.0.3) |
| faster-whisper | `whisper` | MIT | Dubbing transcription verified (1.2.1, `small` model) |
| pyannote.audio | not declared | MIT (model weights have separate terms) | Speaker diarization adapter reports unavailable |
| argostranslate | not declared | MIT (some language packages have their own licenses) | Translation adapter reports unavailable |
| demucs | not declared | MIT | Optional stem separation adapter reports unavailable |
| maya3 (`maya2-native`) | not declared | Apache-2.0 (upstream), Linux only | Adapter implemented; unavailable on Windows |

## System tools

| Tool | Verified version | License | Used for |
| --- | --- | --- | --- |
| FFmpeg / ffprobe | 6.1.1 (on PATH) | FFmpeg license (LGPL-2.1+ or GPL depending on build) | Loudness normalization (EBU R128), format conversion (MP3/FLAC/OGG), video probing, audio extraction, video muxing with subtitles |

FFmpeg is not redistributed by VELORA. Install it yourself and make sure your build
meets your distribution requirements.

## Desktop application (Flutter / Dart)

| Package | License | Used for |
| --- | --- | --- |
| Flutter SDK 3.50.4 | BSD-3-Clause | Windows desktop shell |
| http | BSD-3-Clause | REST calls to the local API |
| provider | MIT | Application state |
| audioplayers | MIT | Audio playback of generated and reference audio |
| file_selector | BSD-3-Clause | Native open/save dialogs |
| flutter_svg | MIT | SVG brand icons and logo |
| record | BSD-3-Clause | Microphone recording for voice references |

Resolved versions are pinned in `apps/desktop/pubspec.lock`.

## Design assets

The images, icons, fonts (outlined by the system) and brand assets under
`design/` and `apps/desktop/assets/` were created for this project and are
distributed under the repository license unless a file states otherwise.

## Notes

- This file is a summary, not legal advice. Review each license before
  redistributing binaries or models.
- VELORA does not include model weights in its installer or repository. See
  `MODEL_LICENSES.md`.
