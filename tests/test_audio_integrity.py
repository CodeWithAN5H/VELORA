"""Phase 1 regression tests for audio integrity, trimming, dubbing mix, and muxing."""
from __future__ import annotations

from pathlib import Path
from unittest.mock import patch

import numpy as np
import soundfile as sf

from velora_core.audio import ffmpeg, wav
from velora_core.generation.service import SpeechRequest, _trim_edge_silence
from velora_core.model_adapters.base import SynthesisResult
from velora_core.storage.db import utcnow


def _sine(seconds: float, sr: int, amp: float = 0.3, freq: float = 440.0) -> np.ndarray:
    t = np.arange(int(round(seconds * sr)), dtype=np.float32) / sr
    return (amp * np.sin(2 * np.pi * freq * t)).astype(np.float32)


def test_trim_edge_silence_preserves_soft_consonant_tail_and_pad() -> None:
    sr = 24000
    lead_sil = np.zeros(int(0.20 * sr), dtype=np.float32)
    body = _sine(0.40, sr, amp=0.35)
    # Soft -52 dB trailing fricative burst (previously sliced off by -50 dB peak trim)
    soft_amp = 10 ** (-52.0 / 20.0)
    tail_consonant = _sine(0.06, sr, amp=soft_amp, freq=3200.0)
    trail_sil = np.zeros(int(0.30 * sr), dtype=np.float32)
    clip = np.concatenate([lead_sil, body, tail_consonant, trail_sil])

    trimmed = _trim_edge_silence(clip, sr)
    # Must retain the body + soft consonant tail + ~80 ms real trailing pad (well over 20 ms)
    min_expected = int((0.04 + 0.40 + 0.06 + 0.07) * sr)
    assert len(trimmed) >= min_expected
    # Must still be shorter than the full padded clip (did trim excess outer silence)
    assert len(trimmed) < len(clip)
    # Soft consonant tail energy must still be present near the trimmed end
    tail_window = trimmed[-int(0.15 * sr) :]
    assert float(np.max(np.abs(tail_window))) >= soft_amp * 0.9


def test_trim_edge_silence_handles_empty_silent_and_stereo() -> None:
    sr = 24000
    empty = np.zeros(0, dtype=np.float32)
    assert _trim_edge_silence(empty, sr).size == 0

    silent = np.zeros(sr // 2, dtype=np.float32)
    assert len(_trim_edge_silence(silent, sr)) == len(silent)

    mono = np.concatenate([np.zeros(int(0.1 * sr), dtype=np.float32), _sine(0.2, sr), np.zeros(int(0.2 * sr), dtype=np.float32)])
    stereo = np.stack([mono, mono], axis=1)
    out = _trim_edge_silence(stereo, sr)
    assert out.ndim == 2 and out.shape[1] == 2
    assert out.shape[0] < stereo.shape[0]


def test_mux_video_never_uses_shortest_and_pads_when_audio_longer(tmp_path: Path) -> None:
    video = tmp_path / "in.mp4"
    audio = tmp_path / "mix.wav"
    out = tmp_path / "out.mp4"
    video.write_bytes(b"v")
    audio.write_bytes(b"a")

    recorded: list[list[str]] = []

    def fake_run(args: list[str], timeout: int = 600):
        recorded.append(args)
        return None

    def fake_probe(path):
        return {"duration": 8.08} if Path(path) == video else {"duration": 8.35}

    with patch.object(ffmpeg, "probe", side_effect=fake_probe), patch.object(ffmpeg, "_run", side_effect=fake_run):
        ffmpeg.mux_video(video, audio, out, pad_video=True)

    assert len(recorded) == 1
    cmd = recorded[0]
    assert "-shortest" not in cmd
    assert "-vf" in cmd
    vf_val = cmd[cmd.index("-vf") + 1]
    assert "tpad=stop_mode=clone:stop_duration=0.270" in vf_val
    assert "libx264" in cmd


def test_mux_video_stream_copies_when_audio_fits_video(tmp_path: Path) -> None:
    video = tmp_path / "in.mp4"
    audio = tmp_path / "mix.wav"
    out = tmp_path / "out.mp4"
    video.write_bytes(b"v")
    audio.write_bytes(b"a")

    recorded: list[list[str]] = []

    def fake_run(args: list[str], timeout: int = 600):
        recorded.append(args)
        return None

    def fake_probe(path):
        return {"duration": 8.08} if Path(path) == video else {"duration": 7.90}

    with patch.object(ffmpeg, "probe", side_effect=fake_probe), patch.object(ffmpeg, "_run", side_effect=fake_run):
        ffmpeg.mux_video(video, audio, out, pad_video=True)

    cmd = recorded[0]
    assert "-shortest" not in cmd
    assert "-vf" not in cmd
    assert cmd[cmd.index("-c:v") + 1] == "copy"


def test_dubbing_mix_preserves_overrun_and_reports_overlaps(velora, tmp_path: Path) -> None:
    sr = 48000
    did = "dub_test_integrity"
    workdir = velora.dubbing.workdir(did)
    source = workdir / "source.wav"
    wav.save_audio(source, _sine(2.0, sr, amp=0.1), sr)
    now = utcnow()
    velora.db.insert(
        "dubbing_jobs",
        {
            "id": did,
            "title": "Integrity test",
            "source_path": str(source),
            "target_language": "en",
            "status": "generated",
            "current_step": "generate",
            "created_at": now,
            "updated_at": now,
            "meta": {"media": {"duration": 2.0}, "has_video": False},
        },
    )

    # Seg 1: 0.00 -> 1.20 s (overlaps Seg 2 by 200 ms)
    p1 = tmp_path / "seg1.wav"
    wav.save_audio(p1, _sine(1.20, sr, amp=0.6, freq=300.0), sr)
    a1 = velora.generation._register_asset(p1, source="dubbing", meta={"filename": "seg1.wav"})

    # Seg 2: 1.00 -> 2.30 s (extends 300 ms past media.duration = 2.0 s)
    p2 = tmp_path / "seg2.wav"
    wav.save_audio(p2, _sine(1.30, sr, amp=0.6, freq=600.0), sr)
    a2 = velora.generation._register_asset(p2, source="dubbing", meta={"filename": "seg2.wav"})

    velora.db.insert(
        "dubbing_segments",
        {
            "id": "seg_1",
            "dubbing_id": did,
            "position": 0,
            "start": 0.0,
            "end": 1.0,
            "speaker": "Speaker 1",
            "source_text": "One",
            "translated_text": "One",
            "audio_asset_id": a1["id"],
            "generated_duration": 1.20,
            "status": "ready",
            "meta": {},
        },
    )
    velora.db.insert(
        "dubbing_segments",
        {
            "id": "seg_2",
            "dubbing_id": did,
            "position": 1,
            "start": 1.0,
            "end": 2.0,
            "speaker": "Speaker 1",
            "source_text": "Two",
            "translated_text": "Two",
            "audio_asset_id": a2["id"],
            "generated_duration": 1.30,
            "status": "ready",
            "meta": {},
        },
    )

    mix_path = velora.dubbing.mix(did, original_gain_db=None, target_sr=sr)
    mixed, out_sr = sf.read(str(mix_path), dtype="float32")
    assert out_sr == sr
    # Full 2.30 s audio preserved — zero silent crop at 2.0 s
    assert len(mixed) == int(round(2.30 * sr))
    tail_rms = float(np.sqrt(np.mean(np.square(mixed[int(2.05 * sr) : int(2.25 * sr)]))))
    assert tail_rms > 0.25
    # Anti-clip protection kept output within [-1, 1]
    assert float(np.max(np.abs(mixed))) <= 0.99

    last_mix = velora.dubbing.get(did)["meta"]["last_mix"]
    assert last_mix["overrun_ms"] >= 295.0
    assert len(last_mix["overlaps"]) == 1
    assert last_mix["overlaps"][0]["overlap_ms"] >= 195.0
    assert last_mix["peak_before_limit"] > 1.0


def test_generation_propagates_truncated_warning_from_adapter(velora) -> None:
    sr = 24000

    class _FakeAdapter:
        spec = velora.models.list_models()[0]

        def __init__(self):
            from velora_core.model_adapters.catalog import CATALOG_BY_ID

            self.spec = CATALOG_BY_ID["voxcpm2"]

        def synthesize(self, req):
            return SynthesisResult(
                samples=_sine(0.5, sr, amp=0.3),
                sample_rate=sr,
                meta={"engine": "voxcpm2", "attempts": 3, "truncated_warning": True, "tail_vs_speech_db": -1.2},
            )

    fake = _FakeAdapter()
    with patch.object(velora.models, "ensure_loaded", return_value=fake), patch.object(ffmpeg, "ffmpeg_available", return_value=False):
        result = velora.generation.synthesize(
            SpeechRequest(text="Testing warning propagation.", model_id="voxcpm2", auto_master=False, trim_silence=False)
        )

    assert result["truncated_warning"] is True
    assert result["warnings"]
    stored = velora.generation.get_asset(result["id"])
    assert stored["meta"]["truncated_warning"] is True
    assert stored["meta"]["attempts"] == 3
    assert stored["meta"]["tail_vs_speech_db"] == -1.2
