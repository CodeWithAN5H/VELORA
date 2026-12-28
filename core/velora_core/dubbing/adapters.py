"""Pluggable dubbing adapters: transcription, diarization, translation, separation.

Every adapter reports honest availability. When an optional engine is missing,
the adapter raises EngineUnavailableError with an install hint instead of
returning fake results.
"""
from __future__ import annotations

import importlib.util
import logging
import os
from abc import ABC, abstractmethod
from typing import Any

import httpx

from ..errors import EngineUnavailableError, ValidationError

log = logging.getLogger("velora.dubbing")


# --------------------------------------------------------------------------
# Transcription
# --------------------------------------------------------------------------
class TranscriptionAdapter(ABC):
    name = "base"

    @abstractmethod
    def available(self) -> tuple[bool, str]:
        ...

    @abstractmethod
    def transcribe(self, audio_path: str, language: str | None = None, word_timestamps: bool = False) -> dict[str, Any]:
        """Return {'language', 'language_probability', 'segments': [{start, end, text}]}

        Implementations receive a path to a 16 kHz mono WAV file.
        """


class FasterWhisperTranscriber(TranscriptionAdapter):
    """faster-whisper (CTranslate2) running locally on CPU or CUDA."""

    name = "faster-whisper"

    def __init__(self, model_size: str = "small", device: str = "auto", compute_type: str | None = None):
        self.model_size = model_size
        self.device = device
        self.compute_type = compute_type
        self._model = None

    def available(self) -> tuple[bool, str]:
        if importlib.util.find_spec("faster_whisper") is None:
            return False, "Python package 'faster-whisper' is not installed. Run: pip install faster-whisper"
        return True, "ready"

    def _load(self):
        if self._model is not None:
            return self._model
        from faster_whisper import WhisperModel  # type: ignore

        device = self.device
        compute = self.compute_type
        if device == "auto":
            try:
                import torch  # type: ignore

                device = "cuda" if torch.cuda.is_available() else "cpu"
            except Exception:  # noqa: BLE001
                device = "cpu"
        if compute is None:
            compute = "float16" if device == "cuda" else "int8"
        self._model = WhisperModel(self.model_size, device=device, compute_type=compute)
        return self._model

    def transcribe(self, audio_path: str, language: str | None = None, word_timestamps: bool = False) -> dict[str, Any]:
        ok, reason = self.available()
        if not ok:
            raise EngineUnavailableError(reason, hint="Install faster-whisper to enable transcription.")
        model = self._load()
        # Decode with VELORA's own audio loader (soundfile + FFmpeg) and pass a 16 kHz
        # mono float32 array. This avoids PyAV version differences in faster-whisper's
        # own file decoder.
        from ..audio.wav import load_audio, to_mono

        samples, sr = load_audio(audio_path, target_sr=16000)
        if sr != 16000:
            raise EngineUnavailableError(f"Transcription needs 16 kHz audio, got {sr} Hz.")
        audio_input = to_mono(samples).astype("float32", copy=False)
        segments_iter, info = model.transcribe(
            audio_input,
            language=None if language in (None, "", "auto") else language,
            word_timestamps=word_timestamps,
            vad_filter=True,
            beam_size=5,
        )
        segments = []
        for seg in segments_iter:
            item = {
                "start": round(float(seg.start), 3),
                "end": round(float(seg.end), 3),
                "text": (seg.text or "").strip(),
            }
            if word_timestamps and getattr(seg, "words", None):
                item["words"] = [
                    {"start": round(float(w.start), 3), "end": round(float(w.end), 3), "word": w.word, "probability": round(float(w.probability), 3)}
                    for w in seg.words
                ]
            if item["text"]:
                segments.append(item)
        return {
            "language": info.language,
            "language_probability": round(float(info.language_probability), 3),
            "duration": round(float(info.duration), 3),
            "segments": segments,
            "engine": self.name,
            "model": self.model_size,
        }


# --------------------------------------------------------------------------
# Diarization
# --------------------------------------------------------------------------
class DiarizationAdapter(ABC):
    name = "base"

    @abstractmethod
    def available(self) -> tuple[bool, str]:
        ...

    @abstractmethod
    def diarize(self, audio_path: str, segments: list[dict[str, Any]]) -> list[dict[str, Any]]:
        """Return segments with a 'speaker' key added."""


class SingleSpeakerDiarizer(DiarizationAdapter):
    """Always-available fallback. Labels all speech as Speaker 1 and asks the user to correct it."""

    name = "single-speaker"

    def available(self) -> tuple[bool, str]:
        return True, "Fallback diarizer: all segments get Speaker 1. Correct speakers manually."

    def diarize(self, audio_path: str, segments: list[dict[str, Any]]) -> list[dict[str, Any]]:
        return [{**seg, "speaker": seg.get("speaker") or "Speaker 1"} for seg in segments]


class PyannoteDiarizer(DiarizationAdapter):
    """Optional pyannote.audio diarizer (needs a Hugging Face token and accepted model terms)."""

    name = "pyannote"

    def __init__(self, token: str | None = None):
        self.token = token or os.environ.get("HF_TOKEN")

    def available(self) -> tuple[bool, str]:
        try:
            # find_spec on a dotted name imports the parent package and raises
            # ModuleNotFoundError when the parent is missing.
            found = importlib.util.find_spec("pyannote.audio") is not None
        except ModuleNotFoundError:
            found = False
        if not found:
            return False, "Optional package 'pyannote.audio' is not installed."
        if not self.token:
            return False, "Set HF_TOKEN to use pyannote speaker diarization."
        return True, "ready"

    def diarize(self, audio_path: str, segments: list[dict[str, Any]]) -> list[dict[str, Any]]:
        ok, reason = self.available()
        if not ok:
            raise EngineUnavailableError(reason)
        from pyannote.audio import Pipeline  # type: ignore

        pipeline = Pipeline.from_pretrained("pyannote/speaker-diarization-3.1", use_auth_token=self.token)
        annotation = pipeline(audio_path)
        turns = [(turn.start, turn.end, label) for turn, label in annotation.itertracks(yield_label=True)]
        out = []
        for seg in segments:
            mid = (seg["start"] + seg["end"]) / 2.0
            best = None
            best_overlap = 0.0
            for start, end, label in turns:
                overlap = max(0.0, min(end, seg["end"]) - max(start, seg["start"]))
                if start <= mid <= end and overlap >= best_overlap:
                    best, best_overlap = label, overlap
                elif overlap > best_overlap:
                    best, best_overlap = label, overlap
            speaker = f"Speaker {int(best.split('_')[-1]) + 1}" if best and best.split("_")[-1].isdigit() else "Speaker 1"
            out.append({**seg, "speaker": speaker})
        return out


# --------------------------------------------------------------------------
# Translation
# --------------------------------------------------------------------------
class TranslationAdapter(ABC):
    name = "base"

    @abstractmethod
    def available(self) -> tuple[bool, str]:
        ...

    @abstractmethod
    def translate(self, texts: list[str], source_lang: str | None, target_lang: str) -> list[str]:
        ...


class IdentityTranslator(TranslationAdapter):
    """Keeps source text. Used when the user writes or edits the target text manually."""

    name = "manual"

    def available(self) -> tuple[bool, str]:
        return True, "Copies source text; edit the target lines manually."

    def translate(self, texts: list[str], source_lang: str | None, target_lang: str) -> list[str]:
        return list(texts)


class OpenAICompatibleTranslator(TranslationAdapter):
    """Uses a local OpenAI-compatible LLM server (Ollama, llama.cpp, LM Studio) for natural adaptation."""

    name = "local-llm"

    def __init__(self, base_url: str | None = None, model: str | None = None, api_key: str | None = None):
        self.base_url = (base_url or os.environ.get("VELORA_TRANSLATE_BASE_URL") or "").rstrip("/")
        self.model = model or os.environ.get("VELORA_TRANSLATE_MODEL") or ""
        self.api_key = api_key or os.environ.get("VELORA_TRANSLATE_API_KEY") or ""

    def available(self) -> tuple[bool, str]:
        if not self.base_url or not self.model:
            return False, "Set VELORA_TRANSLATE_BASE_URL and VELORA_TRANSLATE_MODEL to point at a local LLM server."
        return True, "ready"

    def translate(self, texts: list[str], source_lang: str | None, target_lang: str) -> list[str]:
        ok, reason = self.available()
        if not ok:
            raise EngineUnavailableError(reason)
        headers = {"Content-Type": "application/json"}
        if self.api_key:
            headers["Authorization"] = f"Bearer {self.api_key}"
        out: list[str] = []
        for text in texts:
            prompt = (
                f"Translate the following spoken dialogue line from {source_lang or 'the source language'} "
                f"into {target_lang}. Keep meaning, emotion and character personality. Produce natural spoken "
                f"dialogue, not a literal translation. Return only the translated line.\n\n{text}"
            )
            payload = {
                "model": self.model,
                "messages": [
                    {"role": "system", "content": "You are a professional dialogue localization translator."},
                    {"role": "user", "content": prompt},
                ],
                "temperature": 0.3,
            }
            try:
                resp = httpx.post(f"{self.base_url}/chat/completions", json=payload, headers=headers, timeout=120)
                resp.raise_for_status()
                data = resp.json()
                out.append(data["choices"][0]["message"]["content"].strip())
            except Exception as exc:  # noqa: BLE001
                raise EngineUnavailableError(f"Local translation server failed: {exc}") from exc
        return out


class ArgosTranslator(TranslationAdapter):
    """Offline neural translation via argostranslate (optional package)."""

    name = "argos"

    def available(self) -> tuple[bool, str]:
        if importlib.util.find_spec("argostranslate") is None:
            return False, "Python package 'argostranslate' is not installed. Run: pip install argostranslate"
        return True, "ready"

    def translate(self, texts: list[str], source_lang: str | None, target_lang: str) -> list[str]:
        ok, reason = self.available()
        if not ok:
            raise EngineUnavailableError(reason)
        import argostranslate.package  # type: ignore
        import argostranslate.translate  # type: ignore

        src = source_lang or "en"
        installed = argostranslate.translate.get_installed_languages()
        langs = {lang.code: lang for lang in installed}
        if src not in langs or target_lang not in langs:
            # Try to install the language package automatically.
            argostranslate.package.update_package_index()
            packages = argostranslate.package.get_available_packages()
            match = next((p for p in packages if p.from_code == src and p.to_code == target_lang), None)
            if not match:
                raise ValidationError(f"No offline translation package for {src} -> {target_lang}.")
            argostranslate.package.install_from_path(match.download())
            langs = {lang.code: lang for lang in argostranslate.translate.get_installed_languages()}
        translation = langs[src].get_translation(langs[target_lang])
        return [translation.translate(text) if text.strip() else text for text in texts]


# --------------------------------------------------------------------------
# Background separation
# --------------------------------------------------------------------------
class StemSeparator(ABC):
    name = "base"

    @abstractmethod
    def available(self) -> tuple[bool, str]:
        ...

    @abstractmethod
    def separate(self, audio_path: str, out_dir: str) -> dict[str, str]:
        """Return {'vocals': path, 'background': path}."""


class DemucsSeparator(StemSeparator):
    name = "demucs"

    def available(self) -> tuple[bool, str]:
        if importlib.util.find_spec("demucs") is None:
            return False, "Optional package 'demucs' is not installed. Separation is skipped; original audio is kept and ducked manually."
        return True, "ready"

    def separate(self, audio_path: str, out_dir: str) -> dict[str, str]:
        ok, reason = self.available()
        if not ok:
            raise EngineUnavailableError(reason)
        from pathlib import Path

        import torch  # type: ignore  # noqa: F401
        from demucs.separate import main as demucs_main  # type: ignore

        demucs_main(["-n", "htdemucs", "-o", out_dir, "--two-stems", "vocals", audio_path])
        stem_dir = Path(out_dir) / "htdemucs" / Path(audio_path).stem
        return {
            "vocals": str(stem_dir / "vocals.wav"),
            "background": str(stem_dir / "no_vocals.wav"),
        }


def get_translator(provider: str | None = None, **kwargs: Any) -> TranslationAdapter:
    providers = {
        "manual": IdentityTranslator,
        "none": IdentityTranslator,
        "argos": ArgosTranslator,
        "local-llm": OpenAICompatibleTranslator,
    }
    key = (provider or os.environ.get("VELORA_TRANSLATE_PROVIDER") or "auto").lower()
    if key == "auto":
        for candidate in (OpenAICompatibleTranslator(**kwargs), ArgosTranslator()):
            if candidate.available()[0]:
                return candidate
        return IdentityTranslator()
    cls = providers.get(key)
    if cls is None:
        raise ValidationError(f"Unknown translation provider: {provider}", details={"available": list(providers)})
    return cls(**kwargs) if cls is OpenAICompatibleTranslator else cls()


def get_transcriber(engine: str | None = None, model_size: str = "small", device: str = "auto") -> TranscriptionAdapter:
    key = (engine or os.environ.get("VELORA_ASR_ENGINE") or "faster-whisper").lower()
    if key in {"faster-whisper", "faster_whisper", "auto"}:
        return FasterWhisperTranscriber(model_size=model_size, device=device)
    raise ValidationError(f"Unknown transcription engine: {engine}", details={"available": ["faster-whisper"]})


def get_diarizer(engine: str | None = None) -> DiarizationAdapter:
    key = (engine or os.environ.get("VELORA_DIARIZATION_ENGINE") or "auto").lower()
    if key in {"pyannote", "auto"}:
        diarizer = PyannoteDiarizer()
        if diarizer.available()[0]:
            return diarizer
        if key == "pyannote":
            return diarizer
    return SingleSpeakerDiarizer()


def get_separator() -> StemSeparator:
    return DemucsSeparator()
