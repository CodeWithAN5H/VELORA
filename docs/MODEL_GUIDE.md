# Model Guide

VELORA never bundles model weights. Each model is downloaded on request and is
governed by the upstream license. See [MODEL_LICENSES.md](../MODEL_LICENSES.md).

## Catalog

| ID | Engine | Languages | Size | VRAM | Status in this build |
| --- | --- | --- | --- | --- | --- |
| `piper-en-us-lessac-medium` | Piper ONNX (CPU) | `en` | ~63 MB | 0 | Installed, verified end to end |
| `piper-hi-in-pratham-medium` | Piper ONNX (CPU) | `hi` | ~63 MB | 0 | In catalog, same code path, not tested |
| `voxcpm2` | VoxCPM2 | 30 languages | ~4.62 GB | ~5 GB measured | Installed and verified on the RTX 3060 (CUDA) |
| `maya2-native` | Maya 2 Native | 12 (English + 11 Indic) | ~5 GB | ~9.2 GB | Adapter written, not verified, Linux only |

The default model is `piper-en-us-lessac-medium`.

## Capabilities

| Capability | Piper EN | Piper HI | VoxCPM2 | Maya 2 Native |
| --- | --- | --- | --- | --- |
| Text to speech | yes | yes | yes | yes |
| Zero-shot cloning | no | no | yes | yes |
| Voice design | no | no | yes | no |
| Emotion control | no | no | yes | no |
| Style instructions | no | no | yes | no |
| Pause cues | yes | yes | yes | yes |
| Emphasis | no | no | no | no |
| Pace control | yes | yes | yes | no |
| Streaming | no | no | yes | yes |
| Fine-tuning | no | no | yes (needs ~20 GB VRAM) | no |
| Output sample rate | 22050 Hz | 22050 Hz | 48000 Hz | 24000 Hz |
| Built-in voices | none | none | none | 20 names |

When a model does not support a control, VELORA hides it in the UI and rejects it
with `capability_error` (HTTP 422) in the API. It does not ignore it silently.

## Piper ONNX (verified CPU engine)

Piper runs on CPU with `onnxruntime` and needs no GPU. It is the reliable
baseline for drafts and narration.

- Package: `pip install piper-tts` (installed in the dev venv, version 1.9.2).
- Weights: from <https://huggingface.co/rhasspy/piper-voices>. The download
  flattens the two files (`.onnx` and `.onnx.json`) to
  `models/<model-id>/`.
- Output: 22050 Hz mono WAV from the engine, then mastered to 48 kHz.
- No built-in voices, no cloning, no emotion presets, no style instructions.
- Pause cues work: `[pause 300ms]`, `[pause 0.4s]`, `[breath]`. A cue without a
  unit, such as `[pause 300]`, stays as literal text.
- Pace works through FFmpeg `atempo` (0.5–2.0), pitch preserved.

Measured on the development machine (Windows 11, i5-14400F, CPU):

| Run | Load time | Audio | Output | RTF | Loudness |
| --- | --- | --- | --- | --- | --- |
| `scripts/smoke_test.py --no-download` | 2.87 s | 2.935 s | 48 kHz WAV | 0.31 | −17.3 LUFS |

RTF is generation time divided by audio length. Lower is faster. These numbers
are one measurement on one machine; your results will differ.

## VoxCPM2 (primary target engine, verified on CUDA)

- Upstream: <https://github.com/OpenBMB/VoxCPM> (Apache-2.0), weights
  `openbmb/VoxCPM2` on Hugging Face.
- Install on the dev machine: `voxcpm` 2.0.3, `torch` 2.9.1+cu128 and
  `torchaudio` 2.9.1+cu128 (Python 3.13.5). `voxcpm` pulls `torchcodec` 1.0.0,
  which is built for a newer torch and fails to import its DLL; VoxCPM2
  generation does not use it.
- Weights: 9 files, 4,960,734,425 bytes (4.62 GB), downloaded through the model
  manager in 387.5 s into `models/voxcpm2`.
- Measured on the RTX 3060 12 GB (Windows 11, 16 GB RAM, CUDA 12.8, bfloat16):

| Run | Time | Audio | Sample rate | RTF | Notes |
| --- | --- | --- | --- | --- | --- |
| Model load | 104.27 s | — | — | — | 4.95 GB torch-allocated VRAM |
| Basic sentence | 29.88 s | 4.085 s | 48 kHz | 7.28 | First call after load (warm-up included) |
| Emotion + style instruction | 7.21 s | 2.657 s | 48 kHz | 2.68 | `happy`, intensity 0.8, instruction, pace 1.05 |
| Zero-shot cloning | 18.28 s | 2.771 s | 48 kHz | 6.55 | Voice profile from an 8.17 s reference |
| Unload | 0.49 s | — | — | — | torch memory back to 0.01 GB |

  Loudness after mastering: −16.7 LUFS (basic), −17.8 LUFS (expressive).
  These are single measurements on one machine; generation time depends on the
  text length and how many audio tokens the model emits.
- Notes for Windows: the adapter calls the model with `optimize=False` (no
  `torch.compile`) and loads `model.safetensors` with the safetensors `pread`
  backend. With the default mmap backend, loading crashed with an access
  violation inside safetensors when torch 2.9.1 + safetensors 0.8.0 ran on
  Windows. See `core/velora_core/model_adapters/voxcpm.py`.
- The upstream project lists Python below 3.13, but load and generation work on
  Python 3.13.5 here.
- The RTX 3060 12 GB fits the model for inference, not for LoRA fine-tuning
  (~20 GB per upstream docs).
- Capabilities in VELORA: 30 languages (see `VOXCPM2_LANGUAGES` in
  `core/velora_core/model_adapters/catalog.py`), zero-shot cloning, voice
  design, style instructions, emotion control, pace, streaming flag.
- **This build:** the adapter calls the `voxcpm` package when it is present.
  Without the package and weights, load and generate return `engine_unavailable`
  with a hint.

## Maya 2 Native (Indic specialist)

- Upstream: <https://github.com/MayaResearch/maya2-native> (Apache-2.0), weights
  `maya-research/maya2-native`.
- Languages: `as`, `bn`, `en`, `gu`, `hi`, `kn`, `ml`, `mr`, `or`, `pa`, `ta`, `te`.
- 20 built-in voices: Ahana, Aarav, Ananya, Arjun, Diya, Ishaan, Kavya, Kunal,
  Meera, Nikhil, Pooja, Rahul, Riya, Rohan, Saanvi, Siddhant, Sneha, Sreekar,
  Vikram, Zoya. Select one with `builtin_voice` (or `voice` in the
  OpenAI-compatible endpoint).
- Needs about 9.2 GB VRAM and according to upstream requires Linux, Python
  3.10–3.12 and CUDA 12.8. It is not supported on Windows.
- **This build:** catalog entry and adapter exist; the environment check reports
  the platform limitation. Not verified.

## Model management

```bash
velora models list
velora models download piper-en-us-lessac-medium --wait
velora models load piper-en-us-lessac-medium --device auto
velora models status
velora models unload
velora models delete piper-en-us-lessac-medium
```

- Downloads run in the background with progress, cancel and download state.
- One model is loaded at a time. Loading another model unloads the current one.
- Loading verifies the weights exist and the environment is ready.
- `--device auto` picks CUDA when the adapter reports it is usable, otherwise CPU.
- GPU memory and CUDA state are read from `nvidia-smi`. When it is absent,
  `gpu.available` is `false`.

See [API.md](API.md) for the model endpoints and [TROUBLESHOOTING.md](TROUBLESHOOTING.md)
for common errors.
