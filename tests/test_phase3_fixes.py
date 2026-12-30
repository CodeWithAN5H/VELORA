"""Phase 3 regression tests for auth/perf, FFmpeg env overrides, capabilities, backups, dialogue, workshop, and cancellable downloads."""
from __future__ import annotations

import threading
import zipfile
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import numpy as np
import soundfile as sf

from velora_core.audio import ffmpeg, wav
from velora_core.generation.service import SpeechRequest
from velora_core.model_adapters.base import SynthesisResult
from velora_core.model_adapters.catalog import CATALOG_BY_ID
from velora_core.model_manager import manager as model_mgr_mod
from velora_core.storage.backup import BackupManager


def _sine(seconds: float, sr: int = 24000, amp: float = 0.25) -> np.ndarray:
    t = np.arange(int(round(seconds * sr)), dtype=np.float32) / sr
    return (amp * np.sin(2 * np.pi * 440.0 * t)).astype(np.float32)


def test_ffmpeg_binary_honors_env_overrides(monkeypatch, tmp_path: Path) -> None:
    bin_dir = tmp_path / "ffbin"
    bin_dir.mkdir()
    fake_ffmpeg = bin_dir / ("ffmpeg.exe" if ffmpeg.os.name == "nt" else "ffmpeg")
    fake_ffmpeg.write_bytes(b"stub")
    monkeypatch.setenv("VELORA_FFMPEG_BIN", str(bin_dir))
    monkeypatch.delenv("VELORA_FFMPEG", raising=False)
    with patch.object(ffmpeg.shutil, "which", return_value=None):
        assert ffmpeg._binary("ffmpeg") == str(fake_ffmpeg)

    custom_exe = tmp_path / "custom_ffprobe.exe"
    custom_exe.write_bytes(b"stub")
    monkeypatch.setenv("VELORA_FFPROBE", str(custom_exe))
    with patch.object(ffmpeg.shutil, "which", return_value=None):
        assert ffmpeg._binary("ffprobe") == str(custom_exe)


def test_voxcpm2_pace_control_declared_honestly() -> None:
    assert CATALOG_BY_ID["voxcpm2"].capabilities.pace_control is False


def test_inline_cues_emit_warnings_when_unsupported(velora) -> None:
    sr = 22050

    class _FakePiper:
        spec = CATALOG_BY_ID["piper-en-us-lessac-medium"]

        def synthesize(self, req):
            return SynthesisResult(samples=_sine(0.3, sr), sample_rate=sr, meta={"engine": "piper"})

    with patch.object(velora.models, "ensure_loaded", return_value=_FakePiper()), patch.object(ffmpeg, "ffmpeg_available", return_value=False):
        res = velora.generation.synthesize(
            SpeechRequest(
                text="Hello [calm] world [emphasis] end.",
                model_id="piper-en-us-lessac-medium",
                auto_master=False,
                trim_silence=False,
            )
        )
    warnings = res.get("warnings") or []
    assert any("[calm]" in w for w in warnings)
    assert any("[emphasis]" in w for w in warnings)
    assert res["format"] == "wav"


def test_wav_load_audio_never_writes_tmp_in_source_dir(tmp_path: Path) -> None:
    src_dir = tmp_path / "generated"
    src_dir.mkdir()
    src = src_dir / "clip.wav"
    wav.save_audio(src, _sine(0.2, sr=22050), 22050)

    def fake_convert(in_path, out_path, sample_rate=None, channels=None):
        assert Path(out_path).parent != src_dir
        wav.save_audio(out_path, _sine(0.2, sr=int(sample_rate or 48000)), int(sample_rate or 48000))
        return Path(out_path)

    with patch.object(ffmpeg, "convert_audio", side_effect=fake_convert):
        data, sr = wav.load_audio(src, target_sr=48000)
    assert sr == 48000
    assert data.size > 0
    assert [p.name for p in src_dir.iterdir()] == ["clip.wav"]


def test_backup_manager_uses_overridden_category_dirs(velora, tmp_path: Path) -> None:
    gen_override = tmp_path / "custom_generated"
    voice_override = tmp_path / "custom_voices"
    gen_override.mkdir()
    voice_override.mkdir()
    (gen_override / "take1.wav").write_bytes(b"GEN")
    (voice_override / "ref1.wav").write_bytes(b"VOC")

    mgr = BackupManager(
        velora.db,
        tmp_path / "backups",
        velora.home,
        category_dirs={"generated": gen_override, "voices": voice_override},
    )
    created = mgr.create(label="override", include_generated=True)
    with zipfile.ZipFile(created["path"]) as zf:
        names = set(zf.namelist())
    assert "files/generated/take1.wav" in names
    assert "files/voices/ref1.wav" in names


def test_gpu_info_uses_ttl_cache_and_endpoint_calls_status_once(client, velora) -> None:
    model_mgr_mod.clear_gpu_cache()
    calls = {"n": 0}

    def fake_run(*args, **kwargs):
        calls["n"] += 1
        return SimpleNamespace(returncode=0, stdout="RTX 3060, 12288, 1024, 11264, 42, 5\n")

    with patch.object(model_mgr_mod.subprocess, "run", side_effect=fake_run):
        first = model_mgr_mod.gpu_info()
        second = model_mgr_mod.gpu_info()
    assert first["available"] is True and second["available"] is True
    assert calls["n"] == 1

    status_calls = {"n": 0}
    orig_status = velora.models.status

    def counting_status():
        status_calls["n"] += 1
        return orig_status()

    with patch.object(velora.models, "status", side_effect=counting_status):
        resp = client.get("/v1/gpu")
    assert resp.status_code == 200
    assert status_calls["n"] == 1


def test_dialogue_line_request_falls_back_for_non_cloning_model(velora) -> None:
    proj = velora.projects.create_project("Test Project")
    scene = velora.projects.create_scene(proj["id"], "Scene 1")
    char = velora.projects.create_character(proj["id"], "Alex", voice_id=None)
    line = velora.projects.add_line(scene["id"], text="Hello world.", character_id=char["id"])
    req = velora.projects._line_request(line, model_id="piper-en-us-lessac-medium", source="dialogue")
    assert req.voice_id is None
    assert req.model_id == "piper-en-us-lessac-medium"


def test_workshop_process_preserves_stereo_when_channels_unspecified(velora, tmp_path: Path) -> None:
    sr = 24000
    left = _sine(0.4, sr, amp=0.2)
    right = _sine(0.4, sr, amp=0.4)
    stereo = np.stack([left, right], axis=1)
    src_path = tmp_path / "stereo.wav"
    sf.write(str(src_path), stereo, sr, subtype="PCM_16")
    asset = velora.generation._register_asset(src_path, source="workshop", meta={"filename": "stereo.wav"})

    processed = velora.workshop.process(asset["id"], fade_in_ms=10.0, channels=None)
    assert processed["metrics"]["channels"] == 2
    assert processed["asset"]["format"] == "wav"


def test_model_download_cancels_between_files(velora, tmp_path: Path) -> None:
    spec = CATALOG_BY_ID["voxcpm2"]
    cancel = threading.Event()
    downloaded: list[str] = []

    class _FakeApi:
        def list_repo_files(self, repo_id):
            return ["config.json", "weights_part1.bin", "weights_part2.bin"]

    def fake_download(repo_id, filename, local_dir):
        downloaded.append(filename)
        cancel.set()  # cancel right after first file
        return str(Path(local_dir) / filename)

    import sys

    fake_hub = SimpleNamespace(HfApi=_FakeApi, hf_hub_download=fake_download, snapshot_download=lambda **k: None)
    with patch.dict(sys.modules, {"huggingface_hub": fake_hub}):
        velora.models._do_download(spec, tmp_path, cancel, {"message": ""})
    assert downloaded == ["config.json"]
