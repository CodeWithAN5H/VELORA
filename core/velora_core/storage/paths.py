"""Safe path handling for user supplied files and storage references."""
from __future__ import annotations

from pathlib import Path

from ..errors import ValidationError

ALLOWED_AUDIO_EXT = {".wav", ".mp3", ".flac", ".ogg", ".m4a", ".aac", ".opus", ".webm"}
ALLOWED_VIDEO_EXT = {".mp4", ".mkv", ".mov", ".avi", ".webm", ".m4v", ".ts", ".flv", ".wmv"}
ALLOWED_UPLOAD_EXT = ALLOWED_AUDIO_EXT | ALLOWED_VIDEO_EXT | {".srt", ".vtt"}


def safe_filename(name: str) -> str:
    """Reduce any user-supplied filename to a safe base name."""
    base = Path(str(name).replace("\\", "/")).name
    base = "".join(ch for ch in base if ch.isalnum() or ch in "._- ()[]")
    base = base.strip(" .")
    return base[:120] or "file"


def ensure_within(path: Path, root: Path) -> Path:
    """Resolve ``path`` and make sure it stays inside ``root`` (blocks traversal)."""
    resolved = Path(path).expanduser().resolve()
    root_resolved = Path(root).expanduser().resolve()
    try:
        resolved.relative_to(root_resolved)
    except ValueError as exc:
        raise ValidationError(
            "Path is outside the allowed storage area.",
            hint="Use relative file IDs returned by the API instead of arbitrary filesystem paths.",
        ) from exc
    return resolved


def validate_extension(filename: str, allowed: set[str]) -> str:
    ext = Path(filename).suffix.lower()
    if ext not in allowed:
        raise ValidationError(
            f"Unsupported file type: {ext or '(none)'}",
            details={"allowed": sorted(allowed)},
        )
    return ext
