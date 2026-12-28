"""Voice library and Audio Workshop tests (real audio files, real processing)."""
from __future__ import annotations

from conftest import make_wav


def _upload_voice(client, name: str = "Narrator", kind: str = "reference"):
    files = {"file": ("reference.wav", make_wav(seconds=3.0, gaps=[(0.1, 0.4), (2.2, 2.6)]), "audio/wav")}
    return client.post("/v1/voices", files=files, data={"name": name, "kind": kind, "language": "en"})


def test_voice_import_rename_waveform_delete(client) -> None:
    created = _upload_voice(client)
    assert created.status_code == 201, created.text
    voice = created.json()
    vid = voice["id"]
    assert vid.startswith("voice_")
    assert voice["kind"] == "reference"
    assert voice["name"] == "Narrator"
    assert voice["reference_duration"] > 2.9
    assert voice["validation_status"] in {"verified", "needs_review"}
    assert voice["has_reference"] is True

    listed = client.get("/v1/voices").json()
    assert [v["id"] for v in listed] == [vid]
    assert client.get("/v1/voices", params={"kind": "cloned"}).json() == []
    assert len(client.get("/v1/voices", params={"q": "Narr"}).json()) == 1

    renamed = client.put(f"/v1/voices/{vid}", json={"name": "Renamed Narrator", "description": "studio take"})
    assert renamed.status_code == 200
    assert renamed.json()["name"] == "Renamed Narrator"
    assert renamed.json()["description"] == "studio take"

    peaks = client.get(f"/v1/voices/{vid}/waveform").json()["peaks"]
    assert 16 <= len(peaks) <= 600
    assert max(peaks) > 0.1

    audio = client.get(f"/v1/voices/{vid}/audio")
    assert audio.status_code == 200
    assert audio.content[:4] == b"RIFF"

    refs = client.get(f"/v1/voices/{vid}/references").json()
    assert len(refs) == 1

    deleted = client.delete(f"/v1/voices/{vid}")
    assert deleted.json()["deleted"] == vid
    assert client.get("/v1/voices").json() == []
    assert client.get(f"/v1/voices/{vid}").status_code == 404


def test_voice_import_rejects_bad_input(client) -> None:
    bad_ext = client.post("/v1/voices", files={"file": ("notes.txt", b"hello", "text/plain")}, data={"name": "Bad"})
    assert bad_ext.status_code == 422
    assert bad_ext.json()["error"]["code"] == "validation_error"

    too_short = client.post("/v1/voices", files={"file": ("tiny.wav", make_wav(seconds=0.1), "audio/wav")}, data={"name": "Tiny"})
    assert too_short.status_code == 422
    assert "short" in too_short.json()["error"]["message"].lower()

    empty = client.post("/v1/voices", files={"file": ("empty.wav", b"", "audio/wav")}, data={"name": "Empty"})
    assert empty.status_code == 422


def test_workshop_import_analyze_process_stitch_batch_export(client) -> None:
    # 2.0 s tone with a silent gap between 0.6 s and 1.0 s.
    clip = make_wav(seconds=2.0, sr=22050, gaps=[(0.6, 1.0)])
    imported = client.post("/v1/workshop/import", files={"file": ("take.wav", clip, "audio/wav")})
    assert imported.status_code == 201, imported.text
    details = imported.json()
    asset = details["asset"]
    aid = asset["id"]
    metrics = details["metrics"]
    assert abs(metrics["duration"] - 2.0) < 0.05
    assert metrics["sample_rate"] == 22050
    assert details["waveform"] and max(details["waveform"]) > 0.2
    gaps = metrics["silence_gaps"]
    assert gaps, "expected the silent gap to be detected"
    assert abs(gaps[0]["start"] - 0.6) < 0.05 and abs(gaps[0]["end"] - 1.0) < 0.08
    assert metrics["peak_db"] < 0 and metrics["lufs"] < 0

    assert client.get("/v1/workshop").json()[0]["id"] == aid

    # Trim + fades + peak normalize.
    processed = client.post(
        f"/v1/workshop/{aid}/process",
        json={"trim_start": 0.1, "trim_end": 1.8, "fade_in_ms": 20, "fade_out_ms": 20, "normalize_peak_db": -1.0, "output_format": "wav", "filename": "take_clean"},
    )
    assert processed.status_code == 201, processed.text
    p = processed.json()
    pid = p["asset"]["id"]
    assert pid != aid
    assert abs(p["metrics"]["duration"] - 1.7) < 0.06
    assert abs(p["metrics"]["peak_db"] - (-1.0)) < 0.15
    ops = p["asset"]["meta"]["operations"]
    assert ops["trim_start"] == 0.1 and ops["normalize_peak_db"] == -1.0

    # Remove silence gaps.
    cleaned = client.post(f"/v1/workshop/{aid}/process", json={"remove_silence": True, "silence_threshold_db": -44, "min_silence_ms": 200})
    assert cleaned.status_code == 201
    c = cleaned.json()
    assert c["asset"]["meta"]["operations"]["removed_gaps"] >= 1
    assert c["metrics"]["duration"] < 1.8

    # LUFS loudness normalization (FFmpeg).
    lufs = client.post(f"/v1/workshop/{pid}/process", json={"target_lufs": -16, "output_format": "wav"})
    assert lufs.status_code == 201, lufs.text
    assert abs(lufs.json()["metrics"]["lufs"] - (-16.0)) < 2.0

    # Invalid trim range is rejected.
    bad = client.post(f"/v1/workshop/{aid}/process", json={"trim_start": 1.5, "trim_end": 0.5})
    assert bad.status_code == 422
    assert bad.json()["error"]["code"] == "validation_error"

    # Stitch two clips with a gap.
    second = client.post("/v1/workshop/import", files={"file": ("one.wav", make_wav(seconds=1.0), "audio/wav")}).json()["asset"]["id"]
    stitched = client.post("/v1/workshop/stitch", json={"asset_ids": [second, second], "gap_ms": 250, "output_format": "wav"})
    assert stitched.status_code == 201, stitched.text
    sd = stitched.json()
    assert abs(sd["metrics"]["duration"] - 2.25) < 0.08
    assert sd["asset"]["meta"]["stitched_from"] == [second, second]

    single = client.post("/v1/workshop/stitch", json={"asset_ids": [second]})
    assert single.status_code == 422

    # Batch process.
    batch = client.post("/v1/workshop/batch", json={"asset_ids": [second, aid], "options": {"fade_in_ms": 15, "output_format": "wav"}})
    assert batch.status_code == 200
    results = batch.json()
    assert len(results) == 2 and all(r["ok"] for r in results)
    assert all(r["result"]["asset"]["id"] not in {second, aid} for r in results)

    # Export to MP3 and delete the export again.
    exported = client.post(f"/v1/assets/{second}/export", json={"format": "mp3"})
    assert exported.status_code == 201, exported.text
    exp = exported.json()
    assert exp["id"] != second
    mp3 = client.get(f"/v1/assets/{exp['id']}")
    assert mp3.status_code == 200 and len(mp3.content) > 500
    assert mp3.content[:4] != b"RIFF"
    assert client.delete(f"/v1/assets/{exp['id']}").json()["deleted"] == exp["id"]
    assert client.get(f"/v1/assets/{exp['id']}").status_code == 404
