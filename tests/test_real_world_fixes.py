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


def test_multi_segment_generation_anchors_speaker_and_shares_seed(velora) -> None:
    sr = 24000
    seen_requests: list[SynthesisRequest] = []
    anchor_existed_on_seg2: list[bool] = []

    class _FakeVox:
        spec = CATALOG_BY_ID["voxcpm2"]

        def synthesize(self, req: SynthesisRequest) -> SynthesisResult:
            seen_requests.append(req)
            if len(seen_requests) == 2:
                anchor_existed_on_seg2.append(bool(req.reference_audio and Path(req.reference_audio).exists()))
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
    # Same deterministic session seed passed to every segment
    assert seen_requests[0].seed is not None
    assert seen_requests[0].seed == seen_requests[1].seed
    # Segment 1 has no reference audio; Segment 2 is anchored to Segment 1's WAV
    assert seen_requests[0].reference_audio is None
    assert seen_requests[1].reference_audio is not None
    assert anchor_existed_on_seg2 == [True]
    # Temp anchor file is cleaned up after synthesis
    assert not Path(seen_requests[1].reference_audio).exists()
    # Both segments receive identical emotion and style instruction
    assert seen_requests[0].emotion == "whispering"
    assert seen_requests[1].emotion == "whispering"
    assert seen_requests[0].instruction == seen_requests[1].instruction
    assert "whisper" in (seen_requests[0].instruction or "").lower()
    stored = velora.generation.get_asset(result["id"])
    assert stored["meta"]["speaker_anchored"] is True
    assert stored["meta"]["session_seed"] == seen_requests[0].seed


def test_voxcpm_control_prompt_is_concise_deduped_and_boosts_cfg(tmp_path: Path) -> None:
    sr = 16000
    ref = tmp_path / "ref.wav"
    ref.write_bytes(b"RIFF")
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
    # 1. With reference audio + whispering, default cfg_value boosts to 2.5 and text has space after ')'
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
    assert calls[0]["text"].lower().count("whisper") >= 1
    assert not calls[0]["text"].startswith("(whispering, whispering")
    assert calls[0]["cfg_value"] == 2.5

    # 2. Without reference audio + calm, default cfg_value boosts to 2.2
    calm_instr = build_instruction(emotion="calm", intensity=0.7)
    adapter.synthesize(
        SynthesisRequest(
            text="Stay grounded.",
            language="en",
            emotion="calm",
            instruction=calm_instr,
            cfg_value=2.0,
        )
    )
    assert calls[1]["text"].startswith("(calm,")
    assert ") Stay grounded." in calls[1]["text"]
    assert calls[1]["cfg_value"] == 2.2

    # 3. Explicit custom cfg_value is respected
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
    assert calls[2]["cfg_value"] == 3.0
