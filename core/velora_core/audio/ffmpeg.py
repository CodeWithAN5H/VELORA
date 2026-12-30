"""FFmpeg / FFprobe integration: probing, extraction, conversion, muxing."""
from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path
from typing import Any

from ..errors import AudioProcessingError


def _binary(name: str) -> str | None:
    # Honor explicit environment variable overrides before falling back to PATH.
    specific = os.environ.get(f"VELORA_{name.upper()}")
    if specific:
        p = Path(specific)
        if p.is_file():
            return str(p)
        candidate = p / (f"{name}.exe" if os.name == "nt" else name)
        if candidate.is_file():
            return str(candidate)
    bin_dir = os.environ.get("VELORA_FFMPEG_BIN")
    if bin_dir:
        p = Path(bin_dir)
        if p.is_file() and p.stem.lower() == name.lower():
            return str(p)
        candidate = p / (f"{name}.exe" if os.name == "nt" else name)
        if candidate.is_file():
            return str(candidate)
        plain = p / name
        if plain.is_file():
            return str(plain)
    return shutil.which(name)


def ffmpeg_available() -> bool:
    return _binary("ffmpeg") is not None and _binary("ffprobe") is not None


def _run(args: list[str], timeout: int = 600) -> subprocess.CompletedProcess:
    exe = _binary(args[0]) or args[0]
    cmd = [exe, *args[1:]]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, encoding="utf-8", errors="replace")
    except FileNotFoundError as exc:
        raise AudioProcessingError(
            f"{args[0]} was not found on PATH.",
            hint="Install FFmpeg and add it to PATH, or set VELORA_FFMPEG_BIN.",
        ) from exc
    except subprocess.TimeoutExpired as exc:
        raise AudioProcessingError(f"{args[0]} timed out after {timeout} seconds.") from exc
    if proc.returncode != 0:
        tail = (proc.stderr or proc.stdout or "").strip().splitlines()[-6:]
        raise AudioProcessingError(f"{args[0]} failed: {' | '.join(tail) or 'unknown error'}")
    return proc


def probe(path: str | Path) -> dict[str, Any]:
    """Return normalized media info for an audio or video file."""
    path = Path(path)
    proc = _run(
        [
            "ffprobe",
            "-v",
            "error",
            "-print_format",
            "json",
            "-show_format",
            "-show_streams",
            str(path),
        ]
    )
    raw = json.loads(proc.stdout or "{}")
    fmt = raw.get("format", {})
    streams = raw.get("streams", [])
    audio = next((s for s in streams if s.get("codec_type") == "audio"), None)
    video = next((s for s in streams if s.get("codec_type") == "video"), None)
    return {
        "path": str(path),
        "duration": float(fmt.get("duration") or 0.0),
        "size_bytes": int(fmt.get("size") or path.stat().st_size),
        "format": fmt.get("format_name", ""),
        "bit_rate": int(fmt.get("bit_rate") or 0),
        "has_audio": audio is not None,
        "has_video": video is not None,
        "sample_rate": int(audio.get("sample_rate") or 0) if audio else 0,
        "channels": int(audio.get("channels") or 0) if audio else 0,
        "audio_codec": audio.get("codec_name") if audio else None,
        "video_codec": video.get("codec_name") if video else None,
        "width": int(video.get("width") or 0) if video else 0,
        "height": int(video.get("height") or 0) if video else 0,
        "fps": _parse_fps(video.get("avg_frame_rate")) if video else 0.0,
    }


def _parse_fps(value: str | None) -> float:
    if not value or "/" not in value:
        return 0.0
    num, den = value.split("/", 1)
    try:
        return round(float(num) / float(den), 3) if float(den) else 0.0
    except ValueError:
        return 0.0


def extract_audio(video: str | Path, out_wav: str | Path, sample_rate: int = 24000, channels: int = 1) -> Path:
    out_wav = Path(out_wav)
    out_wav.parent.mkdir(parents=True, exist_ok=True)
    _run(
        [
            "ffmpeg",
            "-y",
            "-i",
            str(video),
            "-vn",
            "-ac",
            str(channels),
            "-ar",
            str(sample_rate),
            "-c:a",
            "pcm_s16le",
            str(out_wav),
        ]
    )
    return out_wav


def convert_audio(
    src: str | Path,
    dst: str | Path,
    *,
    sample_rate: int | None = None,
    channels: int | None = None,
    bitrate: str | None = None,
) -> Path:
    dst = Path(dst)
    dst.parent.mkdir(parents=True, exist_ok=True)
    args = ["ffmpeg", "-y", "-i", str(src), "-vn"]
    if channels:
        args += ["-ac", str(channels)]
    if sample_rate:
        args += ["-ar", str(sample_rate)]
    ext = dst.suffix.lower()
    if ext == ".mp3":
        args += ["-c:a", "libmp3lame", "-b:a", bitrate or "192k"]
    elif ext == ".flac":
        args += ["-c:a", "flac"]
    elif ext == ".wav":
        args += ["-c:a", "pcm_s16le"]
    elif ext == ".ogg":
        args += ["-c:a", "libvorbis", "-q:a", "5"]
    _run([*args, str(dst)])
    return dst


def loudnorm(src: str | Path, dst: str | Path, target_lufs: float = -16.0, true_peak: float = -1.5) -> Path:
    dst = Path(dst)
    dst.parent.mkdir(parents=True, exist_ok=True)
    _run(
        [
            "ffmpeg",
            "-y",
            "-i",
            str(src),
            "-af",
            f"loudnorm=I={target_lufs}:TP={true_peak}:LRA=11",
            "-ar",
            "48000",
            "-c:a",
            "pcm_s16le",
            str(dst),
        ]
    )
    return dst


def mux_video(
    video: str | Path,
    audio: str | Path,
    out_path: str | Path,
    *,
    subtitle: str | Path | None = None,
    pad_video: bool = True,
) -> Path:
    """Combine a video stream with a finished soundtrack and optional subtitles.

    Never passes ``-shortest``, which silently chops trailing dubbed words when
    the soundtrack runs past the video stream end. If the soundtrack is longer
    than the video stream and ``pad_video`` is True, the last video frame is
    cloned (``tpad=stop_mode=clone``) so the full audio ending is preserved.
    """
    out_path = Path(out_path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    pad_seconds = 0.0
    if pad_video:
        try:
            v_info = probe(video)
            a_info = probe(audio)
            v_dur = float(v_info.get("duration") or 0.0)
            a_dur = float(a_info.get("duration") or 0.0)
            if v_dur > 0 and a_dur > v_dur + 0.02:
                pad_seconds = a_dur - v_dur
        except Exception:  # noqa: BLE001
            pad_seconds = 0.0
    args = ["ffmpeg", "-y", "-i", str(video), "-i", str(audio)]
    if subtitle is not None and Path(subtitle).exists():
        args += ["-i", str(subtitle), "-map", "0:v:0", "-map", "1:a:0", "-map", "2:0"]
        args += ["-c:s", "mov_text" if out_path.suffix.lower() in {".mp4", ".mov", ".m4v"} else "srt"]
    else:
        args += ["-map", "0:v:0", "-map", "1:a:0"]
    if pad_seconds > 0:
        args += [
            "-vf",
            f"tpad=stop_mode=clone:stop_duration={pad_seconds:.3f}",
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-crf",
            "18",
            "-pix_fmt",
            "yuv420p",
        ]
    else:
        args += ["-c:v", "copy"]
    args += ["-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", str(out_path)]
    _run(args, timeout=1800)
    return out_path


def make_preview_frame(video: str | Path, out_png: str | Path, at_seconds: float = 1.0) -> Path:
    out_png = Path(out_png)
    out_png.parent.mkdir(parents=True, exist_ok=True)
    _run(["ffmpeg", "-y", "-ss", f"{max(0.0, at_seconds):.3f}", "-i", str(video), "-frames:v", "1", str(out_png)])
    return out_png
