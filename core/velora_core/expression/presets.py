"""Emotion presets and delivery instruction builder.

Controls are only available when the selected model declares the matching capability.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from ..errors import CapabilityError
from ..model_adapters.base import ModelCapabilities


@dataclass(frozen=True)
class EmotionPreset:
    id: str
    name: str
    description: str
    prompt: str
    pace_hint: float
    pause_ms: int

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "name": self.name,
            "description": self.description,
            "pace_hint": self.pace_hint,
            "pause_ms": self.pause_ms,
        }


EMOTION_PRESETS: list[EmotionPreset] = [
    EmotionPreset("neutral", "Neutral", "Balanced natural delivery", "natural, balanced delivery", 1.0, 350),
    EmotionPreset("happy", "Happy", "Brighter lift and smile", "bright, happy and smiling tone", 1.05, 300),
    EmotionPreset("sad", "Sad", "Lower energy, softer edge", "soft, sad and low-energy delivery", 0.9, 450),
    EmotionPreset("angry", "Angry", "Firm attack, tense cadence", "firm, angry and tense delivery", 1.05, 250),
    EmotionPreset("calm", "Calm", "Grounded, unhurried breath", "calm, grounded and unhurried delivery", 0.94, 420),
    EmotionPreset("whispering", "Whispering", "Close intimate breathiness", "close, intimate whisper with soft breathiness", 0.92, 400),
    EmotionPreset("fearful", "Fearful", "Tighter tempo, fragile pitch", "fearful, fragile and slightly shaky delivery", 1.08, 300),
    EmotionPreset("dramatic", "Dramatic", "Weighted cinematic pauses", "dramatic, cinematic delivery with weighted pauses", 0.9, 600),
    EmotionPreset("sarcastic", "Sarcastic", "Dry inflection, wry timing", "dry, sarcastic and wry delivery", 1.0, 380),
]
EMOTIONS_BY_ID = {preset.id: preset for preset in EMOTION_PRESETS}

STYLE_PRESETS = {
    "cinematic_narration": "Cinematic narration",
    "conversational_studio": "Conversational studio",
    "crisp_technical": "Crisp technical",
    "hushed_close_mic": "Hushed close-mic",
}
STYLE_PROMPTS = {
    "cinematic_narration": "cinematic narration style, deliberate phrasing",
    "conversational_studio": "conversational studio style, relaxed and direct",
    "crisp_technical": "crisp technical presentation style, clear articulation",
    "hushed_close_mic": "hushed close-microphone style, intimate proximity",
}


def list_emotions() -> list[dict[str, Any]]:
    return [preset.to_dict() for preset in EMOTION_PRESETS]


def get_emotion(emotion: str | None) -> EmotionPreset:
    if not emotion:
        return EMOTIONS_BY_ID["neutral"]
    key = emotion.strip().lower()
    if key not in EMOTIONS_BY_ID:
        raise CapabilityError(
            f"Unknown emotion preset: {emotion}",
            details={"available": list(EMOTIONS_BY_ID)},
        )
    return EMOTIONS_BY_ID[key]


def available_controls(capabilities: ModelCapabilities) -> dict[str, bool]:
    """Tell the UI exactly which expression controls have a real effect on this model."""
    return {
        "emotion_control": capabilities.emotion_control,
        "style_instructions": capabilities.style_instructions,
        "pace_control": capabilities.pace_control,
        "pause_cues": capabilities.pause_cues,
        "emphasis": capabilities.emphasis,
        "voice_design": capabilities.voice_design,
        "zero_shot_cloning": capabilities.zero_shot_cloning,
        "presets": EMOTIONS_BY_ID and capabilities.emotion_control,
    }


def build_instruction(
    *,
    emotion: str | None,
    intensity: float = 0.7,
    style: str | None = None,
    custom_instruction: str | None = None,
) -> str:
    """Compose a natural-language delivery instruction for style-capable models."""
    parts: list[str] = []
    preset = get_emotion(emotion)
    if preset.id != "neutral":
        strength = "slightly " if intensity < 0.4 else "strongly " if intensity > 0.8 else ""
        parts.append(f"deliver with a {strength}{preset.prompt}")
    if style and style in STYLE_PROMPTS:
        parts.append(STYLE_PROMPTS[style])
    if custom_instruction and custom_instruction.strip():
        parts.append(custom_instruction.strip())
    return ", ".join(parts)


def validate_controls(
    capabilities: ModelCapabilities,
    *,
    emotion: str | None,
    instruction: str | None,
    emphasis: bool,
    pace: float,
    request_reference: bool,
) -> None:
    """Raise a clear CapabilityError when the user asked for a control the model lacks."""
    preset = get_emotion(emotion)
    if preset.id != "neutral" and not (capabilities.emotion_control or capabilities.style_instructions):
        raise CapabilityError(
            f"Model does not support emotion control (requested: {preset.name}).",
            hint="Select a model with style instructions such as VoxCPM2, or set emotion to neutral.",
        )
    if instruction and instruction.strip() and not capabilities.style_instructions:
        raise CapabilityError(
            "Model does not support delivery instructions.",
            hint="Clear the instruction field or select a model with style instructions.",
        )
    if emphasis and not capabilities.emphasis:
        raise CapabilityError(
            "Model does not support emphasis control.",
            hint="Remove emphasis spans or pick a model that supports them.",
        )
    if abs(pace - 1.0) > 1e-3 and not capabilities.pace_control:
        raise CapabilityError(
            "Model does not support speaking pace control.",
            hint="Set pace to 1.0 or pick a model that supports pace control.",
        )
    if request_reference and not capabilities.zero_shot_cloning:
        raise CapabilityError(
            "Model does not support zero-shot voice cloning.",
            hint="Use a built-in voice, or select a cloning model such as VoxCPM2.",
        )
