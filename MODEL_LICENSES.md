# Model Licenses

VELORA never bundles model weights. Each model is downloaded by the user from
the upstream publisher and is used under that publisher's license. This file
records what VELORA knows about each model in its catalog and what was verified
on the development machine.

> Model cards and licenses can change. Always read the upstream model card before
> you download or redistribute weights, and do not assume that the code license and
> the weight license are the same.

## Catalog

### Piper voices (`piper-en-us-lessac-medium`, `piper-hi-in-pratham-medium`)

- **Engine:** Piper (VITS ONNX). Code: MIT (`piper-tts` package, OHF-Voice/piper1-gpl).
- **Weights source:** <https://huggingface.co/rhasspy/piper-voices>
- **Files used:** `en/en_US/lessac/medium/en_US-lessac-medium.onnx(.json)` (~63 MB) and
  `hi/hi_IN/pratham/medium/hi_IN-pratham-medium.onnx(.json)` (~63 MB).
- **License:** stated per voice on the Piper voices repository. Dataset licenses
  for individual voices vary (for example Lessac comes from the Blizzard/lessac
  datasets; check the `MODEL_CARD` file next to each voice upstream).
- **Capabilities in VELORA:** text-to-speech, pace control, pause cues, CPU only.
  No zero-shot voice cloning, no emotion presets, no style prompts, no emphasis.
- **Status on the dev machine:** `piper-en-us-lessac-medium` downloaded and
  verified end-to-end on CPU (see `PROGRESS.md` for measurements).

### VoxCPM2 (`voxcpm2`)

- **Publisher:** OpenBMB — <https://github.com/OpenBMB/VoxCPM>
- **Weights:** `openbmb/VoxCPM2` on Hugging Face (~4.96 GB per upstream).
- **License:** Apache-2.0 (code and weights, per the upstream repository at the time
  of writing; confirm on the model card).
- **Capabilities in VELORA:** multilingual TTS (30 languages), zero-shot voice
  cloning, voice design, style instructions, emotion control, streaming, LoRA
  fine-tuning. Needs Python `torch` + `voxcpm` and about 8 GB VRAM in BF16.
- **Status on the dev machine:** `voxcpm` 2.0.3 and `torch` 2.9.1+cu128 installed;
  weights (4.62 GB) downloaded through VELORA. Load on the RTX 3060 in CUDA
  bfloat16 took 104.3 s and about 4.95 GB of torch-allocated VRAM; basic speech,
  emotion/style controls, zero-shot cloning and unload were verified (see
  `PROGRESS.md` for timings). The adapter uses `optimize=False` and loads the
  safetensors file with the `pread` backend because the default mmap load crashed
  with an access violation on Windows with torch 2.9.1 + safetensors 0.8.0.
- **Note:** LoRA fine-tuning needs about 20 GB VRAM per upstream docs, which
  exceeds the 12 GB RTX 3060 on the dev machine. Use zero-shot cloning there.

### Maya 2 Native (`maya2-native`)

- **Publisher:** Maya Research — <https://github.com/MayaResearch/maya2-native>
- **Weights:** `maya-research/maya2-native` on Hugging Face (about 5 GB).
- **License:** Apache-2.0 (upstream repository, confirm on the model card).
- **Capabilities in VELORA:** streaming TTS for 12 languages (English + 11 Indic),
  20 built-in voices (Ahana, Aarav, Ananya, Arjun, Diya, Ishaan, Kavya, Kunal,
  Meera, Nikhil, Pooja, Rahul, Riya, Rohan, Saanvi, Siddhant, Sneha, Sreekar,
  Vikram, Zoya), zero-shot cloning. About 9.2 GB VRAM.
- **Platform:** upstream requires Linux, Python 3.10–3.12 and CUDA 12.8.
- **Status on the dev machine:** adapter and catalog entry implemented;
  **not verified and unavailable on Windows**. The environment check reports
  the platform limitation honestly.

## Optional tools used by the Dubbing Studio

These are not in the model catalog, but the dubbing pipeline uses them when they
are installed. Without them the related step fails with an explicit error and
hint; nothing is simulated.

| Tool | Purpose | License (upstream) | Status on dev machine |
| --- | --- | --- | --- |
| faster-whisper | Speech transcription (Whisper models) | MIT (code); Whisper weights MIT | Installed (1.2.1); `small` model verified end to end |
| pyannote.audio | Speaker diarization | MIT (code); pretrained weights need a Hugging Face token and accept separate terms | Not installed |
| Argos Translate | Offline translation packages | MIT (code); each language package has its own license | Not installed |
| Local OpenAI-compatible LLM | Translation, style refinement | Depends on the server and model you run | Not configured |
| Demucs | Optional music/voice stem separation | MIT | Not installed |

## User responsibilities

- Only clone voices you own or have explicit permission to use.
- Do not use VELORA for deceptive impersonation, fraud or unauthorized identity
  simulation.
- Generated audio is your content. Keep it out of public releases of this
  repository.
