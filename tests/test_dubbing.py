"""Dubbing pipeline tests that work without ASR/models: import, segments, subtitles, honest failures."""
from __future__ import annotations

from conftest import make_wav


def _import_dub(client, target_language: str = "es"):
    # Audio-only media is accepted, so no FFmpeg video fixture is needed.
    files = {"file": ("clip.wav", make_wav(seconds=2.0), "audio/wav")}
    return client.post("/v1/dubbing/jobs", files=files, data={"target_language": target_language})


def test_dubbing_import_segments_subtitles_and_delete(client) -> None:
    imported = _import_dub(client)
    assert imported.status_code == 201, imported.text
    job = imported.json()
    did = job["id"]
    assert did.startswith("dub_")
    assert job["target_language"] == "es"
    assert job["status"] in {"imported", "audio_extracted"}
    meta = job["meta"]
    assert "media" in meta and meta["media"]["duration"] > 1.9
    assert client.get("/v1/dubbing/jobs").json()[0]["id"] == did

    # Add two segments, then edit them.
    s1 = client.post(f"/v1/dubbing/jobs/{did}/segments", json={"start": 0.0, "end": 1.2, "text": "Hello there.", "speaker": "Speaker 1"})
    assert s1.status_code == 201, s1.text
    seg1 = s1.json()
    s2 = client.post(f"/v1/dubbing/jobs/{did}/segments", json={"start": 1.4, "end": 2.0, "text": "Welcome back.", "speaker": "Speaker 2"}).json()
    seg2 = s2.get("segment") or s2
    seg2_id = seg2["id"]

    patched = client.patch(f"/v1/dubbing/segments/{seg1['id']}", json={"translated_text": "Hola a todos.", "speaker": "Speaker 1"})
    assert patched.status_code == 200

    srt = client.get(f"/v1/dubbing/jobs/{did}/subtitles", params={"fmt": "srt"})
    assert srt.status_code == 200
    assert "Hola a todos." in srt.text
    assert "00:00:00,000 --> 00:00:01,200" in srt.text
    assert "Welcome back." in srt.text  # falls back to source text

    vtt = client.get(f"/v1/dubbing/jobs/{did}/subtitles", params={"fmt": "vtt"})
    assert vtt.text.startswith("WEBVTT")

    edited = "1\n00:00:00,000 --> 00:00:01,200\nHola a todos, editado\n"
    saved = client.put(f"/v1/dubbing/jobs/{did}/subtitles", json={"content": edited, "fmt": "srt"})
    assert saved.status_code == 200 and saved.json()["fmt"] == "srt"

    detail = client.get(f"/v1/dubbing/jobs/{did}").json()
    assert len(detail["segments"]) == 2
    assert {s["id"] for s in detail["segments"]} == {seg1["id"], seg2_id}

    # Assigning a missing voice is rejected cleanly.
    bad_assign = client.post(f"/v1/dubbing/jobs/{did}/assign-voice", json={"speaker": "Speaker 1", "voice_id": "voice_missing"})
    assert bad_assign.status_code == 404

    assert client.delete(f"/v1/dubbing/segments/{seg2_id}").json()["deleted"] == seg2_id
    assert len(client.get(f"/v1/dubbing/jobs/{did}").json()["segments"]) == 1

    assert client.delete(f"/v1/dubbing/jobs/{did}").json()["deleted"] == did
    assert client.get(f"/v1/dubbing/jobs/{did}").status_code == 404


def test_dubbing_manual_translate_copies_source(client) -> None:
    did = _import_dub(client).json()["id"]
    seg = client.post(f"/v1/dubbing/jobs/{did}/segments", json={"start": 0.0, "end": 1.0, "text": "Good evening.", "speaker": "Speaker 1"}).json()
    seg_id = seg.get("id") or (seg.get("segment") or {}).get("id")

    started = client.post(f"/v1/dubbing/jobs/{did}/translate", json={"target_language": "fr", "provider": "manual"})
    assert started.status_code == 202, started.text
    from conftest import wait_job_http

    job = wait_job_http(client, started.json()["id"])
    assert job["status"] == "completed", job
    detail = client.get(f"/v1/dubbing/jobs/{did}").json()
    assert detail["target_language"] == "fr"
    row = next(s for s in detail["segments"] if s["id"] == seg_id)
    assert row["translated_text"] == "Good evening."


def test_dubbing_missing_engine_reports_clearly(client) -> None:
    did = _import_dub(client).json()["id"]
    r = client.post(f"/v1/dubbing/jobs/{did}/transcribe", json={"model_size": "tiny"})
    # faster-whisper is optional: either the request is rejected or the job fails with a hint.
    assert r.status_code in (202, 400, 409, 503)
    if r.status_code == 202:
        from conftest import wait_job_http

        job = wait_job_http(client, r.json()["id"], timeout=30)
        if job["status"] != "completed":
            assert job["error"]["message"]
            assert job["status"] == "failed"


def test_dubbing_export_requires_segments(client) -> None:
    did = _import_dub(client).json()["id"]
    r = client.post(f"/v1/dubbing/jobs/{did}/export", json={"original_gain_db": -12, "include_subtitles": True})
    # Nothing generated yet: the engine must refuse instead of exporting silence.
    assert r.status_code in (400, 409, 422)
    assert r.json()["error"]["message"]
