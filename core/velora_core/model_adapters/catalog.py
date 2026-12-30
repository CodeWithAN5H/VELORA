"""Built-in model catalog. Weights are never bundled; they are downloaded on demand."""
from __future__ import annotations

from .base import ModelCapabilities, ModelSpec

VOXCPM2_LANGUAGES = [
    "ar", "my", "zh", "da", "nl", "en", "fi", "fr", "de", "el", "he", "hi", "id", "it", "ja", "km",
    "ko", "lo", "ms", "no", "pl", "pt", "ru", "es", "sw", "sv", "tl", "th", "tr", "vi",
]
MAYA_LANGUAGES = ["as", "bn", "en", "gu", "hi", "kn", "ml", "mr", "or", "pa", "ta", "te"]

MODEL_CATALOG: list[ModelSpec] = [
    ModelSpec(
        id="piper-en-us-lessac-medium",
        name="Piper English (Lessac, medium)",
        engine="piper",
        family="Piper",
        description=(
            "Compact neural TTS that runs offline on CPU with onnxruntime. A reliable, fast "
            "baseline voice for English narration. No voice cloning and no emotion control."
        ),
        license="See Piper voice model card (upstream dataset licenses vary)",
        source_url="https://huggingface.co/rhasspy/piper-voices",
        hf_repo="rhasspy/piper-voices",
        hf_files=[
            "en/en_US/lessac/medium/en_US-lessac-medium.onnx",
            "en/en_US/lessac/medium/en_US-lessac-medium.onnx.json",
        ],
        capabilities=ModelCapabilities(
            text_to_speech=True,
            zero_shot_cloning=False,
            voice_design=False,
            emotion_control=False,
            style_instructions=False,
            pause_cues=True,
            emphasis=False,
            pace_control=True,
            streaming=False,
            fine_tuning=False,
            output_sample_rates=[22050],
            supported_languages=["en"],
        ),
        size_bytes=63_217_000,
        vram_gb=0.0,
        python_requirement="pip install piper-tts",
        default=True,
    ),
    ModelSpec(
        id="piper-hi-in-pratham-medium",
        name="Piper Hindi (Pratham, medium)",
        engine="piper",
        family="Piper",
        description="Compact Hindi neural TTS on CPU. Good for quick Hindi drafts and previews.",
        license="See Piper voice model card (upstream dataset licenses vary)",
        source_url="https://huggingface.co/rhasspy/piper-voices",
        hf_repo="rhasspy/piper-voices",
        hf_files=[
            "hi/hi_IN/pratham/medium/hi_IN-pratham-medium.onnx",
            "hi/hi_IN/pratham/medium/hi_IN-pratham-medium.onnx.json",
        ],
        capabilities=ModelCapabilities(
            text_to_speech=True,
            zero_shot_cloning=False,
            voice_design=False,
            emotion_control=False,
            style_instructions=False,
            pause_cues=True,
            emphasis=False,
            pace_control=True,
            streaming=False,
            fine_tuning=False,
            output_sample_rates=[22050],
            supported_languages=["hi"],
        ),
        size_bytes=63_000_000,
        vram_gb=0.0,
        python_requirement="pip install piper-tts",
    ),
    ModelSpec(
        id="voxcpm2",
        name="VoxCPM2 (OpenBMB)",
        engine="voxcpm",
        family="VoxCPM",
        description=(
            "Primary engine: 2B multilingual TTS with zero-shot voice cloning, voice design, "
            "style instructions and 48 kHz output. About 8 GB VRAM in BF16."
        ),
        license="Apache-2.0",
        source_url="https://github.com/OpenBMB/VoxCPM",
        hf_repo="openbmb/VoxCPM2",
        hf_files=[],
        capabilities=ModelCapabilities(
            text_to_speech=True,
            zero_shot_cloning=True,
            voice_design=True,
            emotion_control=True,
            style_instructions=True,
            pause_cues=True,
            emphasis=False,
            # VoxCPM2Adapter does not implement pace/time-stretch control yet; keep
            # capability declaration honest so UI sliders do not pretend to work.
            pace_control=False,
            streaming=True,
            fine_tuning=True,
            output_sample_rates=[48000],
            supported_languages=VOXCPM2_LANGUAGES,
        ),
        size_bytes=4_500_000_000,
        vram_gb=8.0,
        python_requirement="pip install voxcpm torch (CUDA 12+)",
        platform_notes=(
            "LoRA fine-tuning needs about 20 GB VRAM per upstream docs, so it exceeds the "
            "RTX 3060 12 GB. Use zero-shot cloning on this GPU."
        ),
    ),
    ModelSpec(
        id="maya2-native",
        name="Maya 2 Native (Indic + English)",
        engine="maya",
        family="Maya",
        description=(
            "Streaming TTS for 12 languages (English + 11 Indic), 20 built-in voices and "
            "zero-shot cloning. Needs about 9.2 GB VRAM at load."
        ),
        license="Apache-2.0",
        source_url="https://github.com/MayaResearch/maya2-native",
        hf_repo="maya-research/maya2-native",
        hf_files=[],
        capabilities=ModelCapabilities(
            text_to_speech=True,
            zero_shot_cloning=True,
            voice_design=False,
            emotion_control=False,
            style_instructions=False,
            pause_cues=True,
            emphasis=False,
            pace_control=False,
            streaming=True,
            fine_tuning=False,
            output_sample_rates=[24000],
            supported_languages=MAYA_LANGUAGES,
            builtin_voices=[
                "Ahana", "Aarav", "Ananya", "Arjun", "Diya", "Ishaan", "Kavya", "Kunal", "Meera", "Nikhil",
                "Pooja", "Rahul", "Riya", "Rohan", "Saanvi", "Siddhant", "Sneha", "Sreekar", "Vikram", "Zoya",
            ],
        ),
        size_bytes=5_000_000_000,
        vram_gb=9.2,
        python_requirement="pip install 'maya3[server] @ git+https://github.com/MayaResearch/maya2-native' --extra-index-url https://download.pytorch.org/whl/cu128",
        platform_notes="Upstream requires Linux, Python 3.10–3.12 and CUDA 12.8. Not supported on Windows.",
    ),
]

CATALOG_BY_ID = {spec.id: spec for spec in MODEL_CATALOG}
