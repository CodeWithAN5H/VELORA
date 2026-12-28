"""Pydantic request/response schemas for the VELORA API."""
from __future__ import annotations

from typing import Any, Literal

from pydantic import BaseModel, Field


class ModelLoadRequest(BaseModel):
    model_id: str = Field(..., examples=["piper-en-us-lessac-medium"])
    device: Literal["auto", "cpu", "cuda"] = "auto"


class SpeechRequestSchema(BaseModel):
    """Native speech request. Also accepts OpenAI-style fields (input, voice, response_format)."""

    text: str | None = None
    input: str | None = Field(default=None, description="OpenAI-compatible alias for text")
    model: str | None = Field(default=None, description="Model id (alias for model_id)")
    model_id: str | None = None
    voice_id: str | None = None
    voice: str | None = Field(default=None, description="OpenAI-compatible voice id or built-in voice name")
    builtin_voice: str | None = None
    language: str = "en"
    emotion: str = "neutral"
    intensity: float = Field(default=0.7, ge=0.0, le=1.0)
    style: str | None = None
    instruction: str | None = None
    pace: float = Field(default=1.0, ge=0.5, le=2.0)
    pause_ms: int | None = Field(default=None, ge=0, le=10_000)
    emphasis: bool = False
    seed: int | None = None
    cfg_value: float = Field(default=2.0, ge=1.0, le=4.0)
    inference_timesteps: int = Field(default=10, ge=4, le=32)
    auto_master: bool = True
    trim_silence: bool = True
    device: Literal["auto", "cpu", "cuda"] = "auto"
    response_format: str | None = Field(default=None, description="OpenAI alias: wav|mp3|flac|ogg")
    async_mode: bool = False

    def resolved_text(self) -> str:
        return (self.text or self.input or "").strip()

    def resolved_model(self) -> str | None:
        return self.model_id or self.model

    def resolved_voice(self) -> tuple[str | None, str | None]:
        """Return (voice_id, builtin_voice)."""
        if self.voice_id:
            return self.voice_id, self.builtin_voice
        if self.voice and not self.builtin_voice:
            # OpenAI-compatible clients send "voice"; resolve as builtin first, then profile id.
            return self.voice, self.voice
        return None, self.builtin_voice


class JobCreateRequest(BaseModel):
    kind: Literal["speech"] = "speech"
    params: SpeechRequestSchema


class ProjectCreateRequest(BaseModel):
    name: str
    kind: str = "dialogue"
    description: str = ""


class SceneCreateRequest(BaseModel):
    title: str


class CharacterCreateRequest(BaseModel):
    name: str
    voice_id: str | None = None
    notes: str = ""
    color: str | None = None


class LineCreateRequest(BaseModel):
    text: str = ""
    character_id: str | None = None
    voice_id: str | None = None
    emotion: str = "neutral"
    instruction: str = ""


class LineUpdateRequest(BaseModel):
    text: str | None = None
    character_id: str | None = None
    voice_id: str | None = None
    emotion: str | None = None
    instruction: str | None = None


class VoiceUpdateRequest(BaseModel):
    name: str | None = None
    kind: str | None = None
    language: str | None = None
    description: str | None = None
    tags: list[str] | None = None
    model_id: str | None = None


class VoicePreviewRequest(BaseModel):
    text: str = ""
    model_id: str | None = None
    language: str | None = None


class ExportRequest(BaseModel):
    format: Literal["wav", "mp3", "flac", "ogg"] = "wav"
    sample_rate: int | None = None
    channels: int | None = None
    bitrate: str | None = None
    normalize_lufs: float | None = None
    filename: str | None = None


class SegmentUpdateRequest(BaseModel):
    start: float | None = None
    end: float | None = None
    speaker: str | None = None
    character_name: str | None = None
    voice_id: str | None = None
    source_text: str | None = None
    translated_text: str | None = None
    emotion: str | None = None
    instruction: str | None = None


class SegmentCreateRequest(BaseModel):
    start: float
    end: float
    text: str
    speaker: str = "Speaker 1"
    translated_text: str = ""


class AssignVoiceRequest(BaseModel):
    speaker: str
    voice_id: str | None = None
    character_name: str | None = None


class DubbingTranscribeRequest(BaseModel):
    language: str | None = None
    word_timestamps: bool = False
    model_size: str = "small"
    engine: str | None = None


class DubbingTranslateRequest(BaseModel):
    target_language: str
    provider: str | None = None


class DubbingGenerateRequest(BaseModel):
    model_id: str | None = None
    auto_fit: bool = False


class DubbingDiarizeRequest(BaseModel):
    engine: str | None = None


class DubbingExportRequest(BaseModel):
    original_gain_db: float | None = -12.0
    include_subtitles: bool = True
    audio_format: str = "wav"
    filename: str | None = None


class SubtitlesUpdateRequest(BaseModel):
    content: str
    fmt: Literal["srt", "vtt"] = "srt"


class WorkshopProcessRequest(BaseModel):
    trim_start: float | None = None
    trim_end: float | None = None
    remove_silence: bool = False
    silence_threshold_db: float = -44.0
    min_silence_ms: float = 250.0
    target_lufs: float | None = None
    normalize_peak_db: float | None = None
    fade_in_ms: float = 0.0
    fade_out_ms: float = 0.0
    output_format: str = "wav"
    sample_rate: int | None = None
    channels: int | None = None
    filename: str | None = None


class WorkshopStitchRequest(BaseModel):
    asset_ids: list[str]
    gap_ms: float = 0.0
    output_format: str = "wav"
    filename: str | None = None


class WorkshopBatchRequest(BaseModel):
    asset_ids: list[str]
    options: WorkshopProcessRequest = WorkshopProcessRequest()


class KeyCreateRequest(BaseModel):
    name: str = "Default key"


class SettingsUpdateRequest(BaseModel):
    prefs: dict[str, Any] | None = None
    storage: dict[str, str | None] | None = None


class StorageUpdateRequest(BaseModel):
    storage: dict[str, str | None]


class TrainingStartRequest(BaseModel):
    model_id: str
    dataset_id: str
    voice_name: str
    method: Literal["lora", "full"] = "lora"
    epochs: int = Field(default=5, ge=1, le=100)
    lora_rank: int = Field(default=32, ge=4, le=128)
