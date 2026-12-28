"""Dubbing package: adapters, pipeline service and subtitle helpers."""
from .adapters import (  # noqa: F401
    ArgosTranslator,
    DemucsSeparator,
    DiarizationAdapter,
    FasterWhisperTranscriber,
    IdentityTranslator,
    OpenAICompatibleTranslator,
    PyannoteDiarizer,
    SingleSpeakerDiarizer,
    StemSeparator,
    TranscriptionAdapter,
    TranslationAdapter,
    get_diarizer,
    get_separator,
    get_transcriber,
    get_translator,
)
from .service import DubbingService, build_subtitles  # noqa: F401
