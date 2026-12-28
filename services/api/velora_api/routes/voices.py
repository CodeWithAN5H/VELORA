"""Voice library routes: import references, zero-shot cloning profiles, previews."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, File, Form, UploadFile, status
from fastapi.responses import FileResponse

from velora_core.errors import ValidationError
from velora_core.storage.paths import ALLOWED_AUDIO_EXT, validate_extension

from ..deps import get_services
from ..schemas import VoicePreviewRequest, VoiceUpdateRequest

router = APIRouter(prefix="/v1/voices", tags=["voices"])


async def _read_upload(file: UploadFile) -> bytes:
    data = await file.read()
    validate_extension(file.filename or "audio.wav", ALLOWED_AUDIO_EXT)
    return data


@router.get("", summary="List voice profiles")
def list_voices(kind: str | None = None, q: str | None = None, app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.voices.list(kind=kind, query=q)


@router.post("", status_code=status.HTTP_201_CREATED, summary="Import reference audio as a voice")
async def create_voice(
    file: UploadFile = File(...),
    name: str = Form(...),
    kind: str = Form("reference"),
    language: str = Form("en"),
    description: str = Form(""),
    app=Depends(get_services),
) -> dict[str, Any]:
    data = await _read_upload(file)
    return app.voices.create_from_bytes(
        filename=file.filename or "reference.wav",
        data=data,
        name=name,
        kind=kind,
        language=language,
        description=description,
    )


@router.post("/clone", status_code=status.HTTP_201_CREATED, summary="Create a zero-shot cloned voice profile")
async def clone_voice(
    file: UploadFile = File(...),
    name: str = Form(...),
    language: str = Form("en"),
    description: str = Form(""),
    model_id: str | None = Form(None),
    app=Depends(get_services),
) -> dict[str, Any]:
    data = await _read_upload(file)
    return app.voices.create_from_bytes(
        filename=file.filename or "reference.wav",
        data=data,
        name=name,
        kind="cloned",
        language=language,
        description=description,
        model_id=model_id,
    )


@router.get("/{voice_id}", summary="Get a voice profile")
def get_voice(voice_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.voices.get(voice_id)


@router.put("/{voice_id}", summary="Update voice metadata")
def update_voice(voice_id: str, body: VoiceUpdateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.voices.update(voice_id, **body.model_dump(exclude_none=True))


@router.delete("/{voice_id}", summary="Delete a voice profile")
def delete_voice(voice_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.voices.delete(voice_id)
    return {"deleted": voice_id}


@router.post("/{voice_id}/references", status_code=status.HTTP_201_CREATED, summary="Add another reference clip")
async def add_reference(voice_id: str, file: UploadFile = File(...), app=Depends(get_services)) -> dict[str, Any]:
    data = await _read_upload(file)
    return app.voices.add_reference(voice_id, file.filename or "reference.wav", data)


@router.get("/{voice_id}/references", summary="List reference clips")
def list_references(voice_id: str, app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.voices.list_references(voice_id)


@router.get("/{voice_id}/audio", summary="Download the reference audio")
def voice_audio(voice_id: str, app=Depends(get_services)) -> FileResponse:
    path = app.voices.reference_file(voice_id)
    if not path or not path.exists():
        raise ValidationError("This voice profile has no reference audio on disk.")
    return FileResponse(path, filename=path.name)


@router.get("/{voice_id}/waveform", summary="Reference waveform peaks")
def voice_waveform(voice_id: str, buckets: int = 120, app=Depends(get_services)) -> dict[str, Any]:
    app.voices.get(voice_id)
    return {"peaks": app.voices.reference_waveform(voice_id, buckets=max(16, min(600, buckets)))}


@router.post("/{voice_id}/preview", status_code=status.HTTP_202_ACCEPTED, summary="Generate a voice preview (job)")
def preview_voice(voice_id: str, body: VoicePreviewRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.generation.preview_voice(voice_id, text=body.text, model_id=body.model_id, language=body.language)
