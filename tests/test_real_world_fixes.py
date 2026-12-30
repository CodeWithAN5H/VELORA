"""Regression tests for real-world audio & GUI bugs (VEL-032, VEL-034, VEL-035)."""
from __future__ import annotations

import threading
import time
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import numpy as np

from velora_core.audio import ffmpeg
from velora_core.expression import build_instruction
from velora_core.generation.service import SpeechRequest
from velora_core.model_adapters.base import SynthesisRequest, SynthesisResult
from velora_core.model_adapters.catalog import CATALOG_BY_ID
from velora_core.model_adapters.voxcpm import VoxCPMAdapter


def _sine(seconds: float, sr: int = 24000, amp: float = 0.25) -> np.ndarray:
    t = np.arange(int(round(seconds * sr)), dtype=np.float32) / sr
    return (amp * np.sin(2 * np.pi * 220.0 * t)).astype(np.float32)


def test_download_worker_emits_progress_events_with_percent_and_speed(velora) -> None:
    events: list[tuple[str, dict]] = []
    velora.models.add_listener(lambda ev, data: events.append((ev, data)))
    spec = CATALOG_BY_ID["piper-en-us-lessac-medium"]
    velora.models._ensure_row(spec.id)
    expected = 1000
    velora.models._progress[spec.id] = {
        "model_id": spec.id,
        "state": "downloading",
        "downloaded_bytes": 0,
        "total_bytes": expected,
        "percent": 0.0,
        "message": "Starting download…",
    }

    def fake_do_download(_spec, dest: Path, _cancel: threading.Event, state: dict) -> None:
        (dest / "part1.bin").write_bytes(b"a" * 400)
        state["message"] = "Downloading part 1…"
        time.sleep(0.7)
        (dest / "part2.bin").write_bytes(b"b" * 350)
        state["message"] = "Downloading part 2…"
        time.sleep(0.7)

    with patch.object(velora.models, "_do_download", side_effect=fake_do_download):
        velora.models._download_worker(spec, expected, threading.Event())

    progress_events = [data for ev, data in events if ev == "model.download.progress"]
    assert progress_events, "Expected model.download.progress events to be emitted"
    assert any(d["downloaded_bytes"] >= 400 and d["percent"] >= 40.0 for d in progress_events)
    assert any(d.get("speed_bps", 0) > 0 for d in progress_events)
    assert any(ev == "model.download.completed" and data["percent"] == 100.0 for ev, data in events)


def test_multi_segment_generation_uses_continuation_and_shares_seed(velora) -> None:
    sr = 24000
    seen_requests: list[SynthesisRequest] = []
    anchor_existed_on_seg2: list[bool] = []

    class _FakeVox:
        spec = CATALOG_BY_ID["voxcpm2"]
        supports_continuation = True

        def synthesize(self, req: SynthesisRequest) -> SynthesisResult:
            seen_requests.append(req)
            if len(seen_requests) == 2:
                anchor_existed_on_seg2.append(bool(req.prompt_audio and Path(req.prompt_audio).exists()))
            return SynthesisResult(samples=_sine(0.5, sr), sample_rate=sr, meta={"engine": "voxcpm2"})

    with patch.object(velora.models, "ensure_loaded", return_value=_FakeVox()), patch.object(ffmpeg, "ffmpeg_available", return_value=False):
        result = velora.generation.synthesize(
            SpeechRequest(
                text="When silence settles across the dome, [pause 0.4s] every distant harmonic becomes clear.",
                model_id="voxcpm2",
                emotion="whispering",
                intensity=0.7,
                auto_master=False,
                trim_silence=False,
            )
        )

    assert len(seen_requests) == 2
    assert seen_requests[0].seed is not None
    assert seen_requests[0].seed == seen_requests[1].seed
    # Segment 1 uses voice-design; Segment 2 continues Segment 1 via prompt_audio + prompt_text
    assert seen_requests[0].reference_audio is None
    assert seen_requests[0].prompt_audio is None
    assert seen_requests[1].reference_audio is None
    assert seen_requests[1].prompt_audio is not None
    assert seen_requests[1].prompt_text == "When silence settles across the dome, "
    assert anchor_existed_on_seg2 == [True]
    assert not Path(seen_requests[1].prompt_audio).exists()
    stored = velora.generation.get_asset(result["id"])
    assert stored["meta"]["speaker_anchored"] is True
    assert stored["meta"]["anchor_mode"] == "continuation"
    assert stored["meta"]["session_seed"] == seen_requests[0].seed


def test_multi_segment_with_reference_uses_ref_continuation(velora, tmp_path: Path) -> None:
    sr = 24000
    ref_wav = tmp_path / "user_ref.wav"
    import soundfile as sf

    sf.write(str(ref_wav), _sine(1.0, sr), sr)
    voice = velora.voices.create_from_bytes(
        filename="user_ref.wav",
        data=ref_wav.read_bytes(),
        name="Test Ref",
        language="en",
    )
    seen_requests: list[SynthesisRequest] = []

    class _FakeVox:
        spec = CATALOG_BY_ID["voxcpm2"]
        supports_continuation = True

        def synthesize(self, req: SynthesisRequest) -> SynthesisResult:
            seen_requests.append(req)
            return SynthesisResult(samples=_sine(0.5, sr), sample_rate=sr, meta={"engine": "voxcpm2"})

    with patch.object(velora.models, "ensure_loaded", return_value=_FakeVox()), patch.object(ffmpeg, "ffmpeg_available", return_value=False):
        result = velora.generation.synthesize(
            SpeechRequest(
                text="First whispered line, [pause 0.4s] second whispered line.",
                model_id="voxcpm2",
                voice_id=voice["id"],
                emotion="whispering",
                auto_master=False,
                trim_silence=False,
            )
        )

    assert len(seen_requests) == 2
    assert seen_requests[0].reference_audio is not None
    assert seen_requests[0].prompt_audio is None
    # Combined ref_continuation locks user reference AND continues Segment 1's whisper
    assert seen_requests[1].reference_audio == seen_requests[0].reference_audio
    assert seen_requests[1].prompt_audio is not None
    assert seen_requests[1].prompt_text == "First whispered line, "
    assert not Path(seen_requests[1].prompt_audio).exists()
    stored = velora.generation.get_asset(result["id"])
    assert stored["meta"]["anchor_mode"] == "ref_continuation"


def test_inline_emotion_change_skips_continuation_so_new_emotion_applies(velora) -> None:
    sr = 24000
    seen_requests: list[SynthesisRequest] = []

    class _FakeVox:
        spec = CATALOG_BY_ID["voxcpm2"]
        supports_continuation = True

        def synthesize(self, req: SynthesisRequest) -> SynthesisResult:
            seen_requests.append(req)
            return SynthesisResult(samples=_sine(0.5, sr), sample_rate=sr, meta={"engine": "voxcpm2"})

    with patch.object(velora.models, "ensure_loaded", return_value=_FakeVox()), patch.object(ffmpeg, "ffmpeg_available", return_value=False):
        result = velora.generation.synthesize(
            SpeechRequest(
                text="[whispering] Stay quiet for a moment. [angry] Now wake up!",
                model_id="voxcpm2",
                emotion="neutral",
                auto_master=False,
                trim_silence=False,
            )
        )

    assert len(seen_requests) == 2
    assert seen_requests[0].emotion == "whispering"
    assert seen_requests[1].emotion == "angry"
    # Emotion changed, so Segment 2 must NOT use continuation (which locks old whisper)
    assert seen_requests[1].prompt_audio is None
    assert seen_requests[1].reference_audio is not None
    stored = velora.generation.get_asset(result["id"])
    assert stored["meta"]["anchor_mode"] == "reference"


def test_voxcpm_control_prompt_continuation_and_cfg_honesty(tmp_path: Path) -> None:
    sr = 16000
    ref = tmp_path / "ref.wav"
    prompt = tmp_path / "prompt.wav"
    ref.write_bytes(b"RIFF")
    prompt.write_bytes(b"RIFF")
    calls: list[dict] = []

    class _FakeModel:
        tts_model = SimpleNamespace(sample_rate=sr)

        def generate(self, **kwargs):
            calls.append(kwargs)
            t = np.arange(int(0.5 * sr), dtype=np.float32) / sr
            fade = np.linspace(1.0, 0.0, int(0.1 * sr), dtype=np.float32)
            body = 0.25 * np.sin(2 * np.pi * 220.0 * t)
            body[-len(fade) :] *= fade
            return body.astype(np.float32)

    adapter = VoxCPMAdapter(CATALOG_BY_ID["voxcpm2"], model_dir=Path("unused"))
    adapter._model = _FakeModel()
    adapter._loaded = True

    instr = build_instruction(emotion="whispering", intensity=0.7)
    # 1. With reference audio + whispering, cfg_value stays honest at 2.0 (no hidden bump)
    adapter.synthesize(
        SynthesisRequest(
            text="Hello world.",
            language="en",
            emotion="whispering",
            instruction=instr,
            reference_audio=str(ref),
            cfg_value=2.0,
        )
    )
    assert calls[0]["text"].startswith("(")
    assert ") Hello world." in calls[0]["text"]
    assert not calls[0]["text"].startswith("(whispering, whispering")
    assert calls[0]["cfg_value"] == 2.0
    assert calls[0]["reference_wav_path"] == str(ref)
    assert "prompt_wav_path" not in calls[0]

    # 2. Combined ref_continuation omits (control) prefix per upstream CLI rules
    adapter.synthesize(
        SynthesisRequest(
            text="Second sentence.",
            language="en",
            emotion="whispering",
            instruction=instr,
            reference_audio=str(ref),
            prompt_audio=str(prompt),
            prompt_text="First sentence. ",
            cfg_value=2.0,
        )
    )
    assert calls[1]["text"] == "Second sentence."
    assert calls[1]["reference_wav_path"] == str(ref)
    assert calls[1]["prompt_wav_path"] == str(prompt)
    assert calls[1]["prompt_text"] == "First sentence. "
    assert calls[1]["cfg_value"] == 2.0

    # 3. Continuation-only omits reference_wav_path and (control) prefix
    adapter.synthesize(
        SynthesisRequest(
            text="Third sentence.",
            language="en",
            emotion="calm",
            instruction=build_instruction(emotion="calm", intensity=0.7),
            prompt_audio=str(prompt),
            prompt_text="First sentence. ",
            cfg_value=2.0,
        )
    )
    assert calls[2]["text"] == "Third sentence."
    assert "reference_wav_path" not in calls[2]
    assert calls[2]["prompt_wav_path"] == str(prompt)
    assert calls[2]["prompt_text"] == "First sentence. "

    # 4. Explicit custom cfg_value is respected
    adapter.synthesize(
        SynthesisRequest(
            text="Custom.",
            language="en",
            emotion="whispering",
            instruction=instr,
            reference_audio=str(ref),
            cfg_value=3.0,
        )
    )
    assert calls[3]["cfg_value"] == 3.0


def test_parse_cues_strips_unsupported_directives_and_warns() -> None:
    from velora_core.generation.service import parse_cues

    warnings: list[str] = []
    segs = parse_cues(
        "[excited] I can't believe we finally made it!\n[pause 1s]\n[whispering] But there's something I need to tell you.\n[pause 0.5s]\n[angry] You lied to me!\n[pause 1s]\n[sad] I trusted you...",
        warnings=warnings,
    )
    assert [s["text"] for s in segs] == [
        "I can't believe we finally made it!",
        "But there's something I need to tell you.",
        "You lied to me!",
        "I trusted you...",
    ]
    assert [s["emotion_override"] for s in segs] == [None, "whispering", "angry", "sad"]
    assert [s["pause_after_ms"] for s in segs] == [1000, 500, 1000, 0]
    assert any("[excited]" in w for w in warnings)

    # Mid-sentence unsupported directive must not shatter the sentence into 3 segments
    mid_warnings: list[str] = []
    mid = parse_cues("Wait [laughs] are you serious? [pause 0.5s] Yes!", warnings=mid_warnings)
    assert [s["text"] for s in mid] == ["Wait are you serious?", "Yes!"]
    assert mid[0]["pause_after_ms"] == 500
    assert any("[laughs]" in w for w in mid_warnings)

    # Malformed pause cue stays inline in one segment and emits a warning
    mal_warnings: list[str] = []
    mal = parse_cues("Keep [pause 300] as text", default_pause_ms=0, warnings=mal_warnings)
    assert [s["text"] for s in mal] == ["Keep [pause 300] as text"]
    assert any("[pause 300]" in w for w in mal_warnings)


def test_only_unsupported_cues_raises_validation_error(velora) -> None:
    import pytest
    from velora_core.errors import ValidationError

    class _FakeVox:
        spec = CATALOG_BY_ID["voxcpm2"]
        supports_continuation = True

    with patch.object(velora.models, "ensure_loaded", return_value=_FakeVox()):
        with pytest.raises(ValidationError) as exc:
            velora.generation.synthesize(SpeechRequest(text="[excited] [soft]", model_id="voxcpm2"))
    assert "[excited]" in str(exc.value)
    assert "[soft]" in str(exc.value)


def test_truncated_first_segment_does_not_poison_anchor(velora) -> None:
    sr = 24000
    seen: list[SynthesisRequest] = []

    class _FakeVox:
        spec = CATALOG_BY_ID["voxcpm2"]
        supports_continuation = True

        def synthesize(self, req: SynthesisRequest) -> SynthesisResult:
            seen.append(req)
            idx = len(seen) - 1
            if idx == 0:
                return SynthesisResult(
                    samples=_sine(0.5, sr),
                    sample_rate=sr,
                    meta={"engine": "voxcpm2", "truncated_warning": True},
                )
            return SynthesisResult(samples=_sine(0.6, sr), sample_rate=sr, meta={"engine": "voxcpm2"})

    with patch.object(velora.models, "ensure_loaded", return_value=_FakeVox()), patch.object(ffmpeg, "ffmpeg_available", return_value=False):
        velora.generation.synthesize(
            SpeechRequest(
                text="Line one. [pause 0.5s] Line two. [pause 0.5s] Line three.",
                model_id="voxcpm2",
                emotion="calm",
                auto_master=False,
                trim_silence=False,
            )
        )

    assert len(seen) == 3
    # Seg 0 failed abrupt-end check, so Seg 1 must NOT anchor to Seg 0
    assert seen[1].reference_audio is None
    assert seen[1].prompt_audio is None
    # Seg 1 was clean, so Seg 2 cleanly continues Seg 1
    assert seen[2].prompt_audio is not None
    assert seen[2].prompt_text == "Line two. "
