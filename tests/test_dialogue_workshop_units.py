"""Dialogue Studio (projects, scenes, characters, lines) and pure audio helper units."""
from __future__ import annotations

import time

import numpy as np

from conftest import make_wav, wait_job_http


def test_dialogue_project_crud_and_scene_lines(client) -> None:
    voice = client.post(
        "/v1/voices",
        files={"file": ("ref.wav", make_wav(seconds=3.0), "audio/wav")},
        data={"name": "Elena — warm", "kind": "reference", "language": "en"},
    ).json()

    created = client.post("/v1/projects", json={"name": "Echoes of Atacama", "kind": "dialogue"})
    assert created.status_code == 201, created.text
    project = created.json()
    pid = project["id"]
    assert pid.startswith("proj_")
    assert project["name"] == "Echoes of Atacama"
    scenes = project["scenes"]
    assert len(scenes) == 1 and scenes[0]["title"] == "Scene 01"
    scene_id = scenes[0]["id"]

    assert [p["id"] for p in client.get("/v1/projects").json()] == [pid]

    scene2 = client.post(f"/v1/projects/{pid}/scenes", json={"title": "Scene 02 · Observatory"}).json()
    assert len(client.get(f"/v1/projects/{pid}").json()["scenes"]) == 2

    character = client.post(f"/v1/projects/{pid}/characters", json={"name": "Elena", "voice_id": voice["id"]})
    assert character.status_code == 201, character.text
    char = character.json()
    assert char["name"] == "Elena" and char["voice_id"] == voice["id"] and char["color"]

    line = client.post(f"/v1/scenes/{scene_id}/lines", json={"text": "When silence settles, we listen.", "character_id": char["id"], "emotion": "calm"})
    assert line.status_code == 201, line.text
    line_id = line.json()["id"]

    patched = client.patch(f"/v1/lines/{line_id}", json={"text": "When silence settles across the dome, we listen.", "emotion": "dramatic"})
    assert patched.status_code == 200
    assert patched.json()["emotion"] == "dramatic"

    scene = client.get(f"/v1/scenes/{scene_id}").json()
    assert len(scene["lines"]) == 1
    row = scene["lines"][0]
    assert row["text"].startswith("When silence settles across")
    assert row["character_name"] == "Elena"
    assert row["voice_name"] and "Elena" in row["voice_name"]

    # Character edits show up in the scene line view.
    renamed = client.patch(f"/v1/characters/{char['id']}", json={"name": "Elena (lead)", "voice_id": voice["id"]})
    assert renamed.status_code == 200, renamed.text
    assert renamed.json()["name"] == "Elena (lead)"
    client.patch(f"/v1/characters/{char['id']}", json={"name": "Elena"})
    assert client.get(f"/v1/scenes/{scene_id}").json()["lines"][0]["voice_name"] and "Elena" in client.get(f"/v1/scenes/{scene_id}").json()["lines"][0]["voice_name"]

    # Export before any line is generated must fail honestly (no silent empty file).
    early = client.post(f"/v1/scenes/{scene_id}/export")
    assert early.status_code in (400, 409, 422)
    assert early.json()["error"]["message"]

    # Batch generation without an installed model: either rejected or the job fails with a clear error.
    gen = client.post(f"/v1/scenes/{scene_id}/generate")
    assert gen.status_code in (202, 400, 409)
    if gen.status_code == 202:
        job = wait_job_http(client, gen.json()["id"])
        assert job["status"] in {"failed", "completed"}
        if job["status"] == "failed":
            assert job["error"]["message"]
        else:
            # No model is installed in this fresh home, so the batch reports per-line errors
            # (or, if a model were present, generated takes).
            result = job["result"]
            assert result["generated"] or result["errors"]

    assert client.delete(f"/v1/lines/{line_id}").json()["deleted"] == line_id
    assert client.get(f"/v1/scenes/{scene_id}").json()["lines"] == []

    assert client.delete(f"/v1/projects/{pid}").json()["deleted"] == pid
    assert client.get(f"/v1/projects/{pid}").status_code == 404
    assert client.delete(f"/v1/scenes/{scene2['id']}").status_code in (200, 404, 405)


def test_parse_cues_and_pause_semantics() -> None:
    from velora_core.generation.service import parse_cues

    segments = parse_cues("First line. [pause 300ms] Second line. Third line.", default_pause_ms=450)
    assert len(segments) == 2
    assert [s["text"] for s in segments] == ["First line.", "Second line. Third line."]
    # A pause cue after a segment sets the gap after that segment.
    assert segments[0]["pause_after_ms"] == 300
    assert segments[-1]["pause_after_ms"] == 0

    # A cue between segments without an explicit pause keeps None ("use request pause_ms").
    neutral = parse_cues("Alpha. [calm] Beta gamma.", default_pause_ms=500)
    assert len(neutral) == 2
    assert neutral[0]["pause_after_ms"] is None
    assert neutral[1]["emotion_override"] == "calm"
    assert neutral[1]["pause_after_ms"] == 0

    milliseconds = parse_cues("One [pause 650ms] Two", default_pause_ms=0)
    assert milliseconds[0]["pause_after_ms"] == 650

    # Unknown bracket text stays literal (no unit means "pause 300" is not a cue).
    literal = parse_cues("Keep [pause 300] as text", default_pause_ms=0)
    assert any("[pause 300]" in seg["text"] for seg in literal)
    # No explicit pause was queued: every segment keeps the default (None) or final-segment 0.
    assert all(seg["pause_after_ms"] in (None, 0) for seg in literal)

    single = parse_cues("Only one sentence here.", default_pause_ms=500)
    assert len(single) == 1 and single[0]["pause_after_ms"] == 0
    assert parse_cues("   ") == []


def test_detect_silence_gaps() -> None:
    from velora_core.audio_workshop.workshop import detect_silence_gaps
    from velora_core.audio.wav import to_mono

    sr = 16000
    t = np.arange(int(2.0 * sr), dtype=np.float32) / sr
    data = (0.4 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
    data[int(0.6 * sr) : int(1.0 * sr)] = 0.0
    gaps = detect_silence_gaps(to_mono(data), sr)
    assert len(gaps) == 1
    assert abs(gaps[0]["start"] - 0.6) < 0.03 and abs(gaps[0]["end"] - 1.0) < 0.05

    tone_only = (0.4 * np.sin(2 * np.pi * 220 * t)).astype(np.float32)
    assert detect_silence_gaps(to_mono(tone_only), sr) == []


def test_build_subtitles_srt_and_vtt() -> None:
    from velora_core.dubbing.service import build_subtitles

    segments = [
        {"start": 0.5, "end": 2.25, "source_text": "Hello there", "translated_text": "Hola a todos"},
        {"start": 3.0, "end": 5.0, "source_text": "Welcome back", "translated_text": ""},
    ]
    srt = build_subtitles(segments, "srt")
    assert "1\n00:00:00,500 --> 00:00:02,250\nHola a todos" in srt
    assert "2\n00:00:03,000 --> 00:00:05,000\nWelcome back" in srt

    source_srt = build_subtitles(segments, "srt", use_translation=False)
    assert "Hello there" in source_srt and "Hola" not in source_srt

    vtt = build_subtitles(segments, "vtt")
    assert vtt.startswith("WEBVTT")
    assert "00:00:00.500 --> 00:00:02.250" in vtt
