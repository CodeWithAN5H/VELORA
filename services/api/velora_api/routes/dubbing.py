"""Dubbing Studio routes: import, transcribe, diarize, translate, map voices, generate, mix, export."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, File, Form, UploadFile, status
from fastapi.responses import FileResponse, JSONResponse, PlainTextResponse

from velora_core.errors import NotFoundError
from velora_core.storage.paths import ALLOWED_UPLOAD_EXT, validate_extension

from ..deps import get_services
from ..schemas import (
    AssignVoiceRequest,
    DubbingDiarizeRequest,
    DubbingExportRequest,
    DubbingGenerateRequest,
    DubbingTranscribeRequest,
    DubbingTranslateRequest,
    SegmentCreateRequest,
    SegmentUpdateRequest,
    SubtitlesUpdateRequest,
)

router = APIRouter(prefix="/v1/dubbing", tags=["dubbing"])


@router.get("/jobs", summary="List dubbing jobs")
def list_jobs(app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.dubbing.list()


@router.post("/jobs", status_code=status.HTTP_201_CREATED, summary="Import a video or audio file for dubbing")
async def import_media(
    file: UploadFile = File(...),
    target_language: str = Form("es"),
    title: str | None = Form(None),
    app=Depends(get_services),
) -> dict[str, Any]:
    validate_extension(file.filename or "video.mp4", ALLOWED_UPLOAD_EXT)
    data = await file.read()
    return app.dubbing.import_video(file.filename or "video.mp4", data, target_language=target_language, title=title)


@router.get("/jobs/{dubbing_id}", summary="Get a dubbing job with segments")
def get_job(dubbing_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.dubbing.get(dubbing_id)


@router.delete("/jobs/{dubbing_id}", summary="Delete a dubbing job")
def delete_job(dubbing_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.dubbing.delete(dubbing_id)
    return {"deleted": dubbing_id}


@router.get("/jobs/{dubbing_id}/preview", summary="Preview frame of the source video")
def preview(dubbing_id: str, app=Depends(get_services)) -> FileResponse:
    path = app.dubbing.preview_path(dubbing_id)
    if not path:
        raise NotFoundError("No preview image is available for this job.")
    return FileResponse(path, media_type="image/png")


@router.post("/jobs/{dubbing_id}/extract", summary="Extract audio from the source media")
def extract(dubbing_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.dubbing.extract_audio(dubbing_id)


@router.post("/jobs/{dubbing_id}/transcribe", status_code=status.HTTP_202_ACCEPTED, summary="Transcribe speech (job)")
def transcribe(dubbing_id: str, body: DubbingTranscribeRequest, app=Depends(get_services)) -> JSONResponse:
    job = app.dubbing.start_transcribe(dubbing_id, **body.model_dump())
    return JSONResponse(status_code=202, content=job)


@router.post("/jobs/{dubbing_id}/diarize", summary="Detect speakers")
def diarize(dubbing_id: str, body: DubbingDiarizeRequest | None = None, app=Depends(get_services)) -> dict[str, Any]:
    return app.dubbing.diarize(dubbing_id, engine=body.engine if body else None)


@router.post("/jobs/{dubbing_id}/translate", status_code=status.HTTP_202_ACCEPTED, summary="Translate segments (job)")
def translate(dubbing_id: str, body: DubbingTranslateRequest, app=Depends(get_services)) -> JSONResponse:
    job = app.dubbing.start_translate(dubbing_id, body.target_language, provider=body.provider)
    return JSONResponse(status_code=202, content=job)


@router.post("/jobs/{dubbing_id}/segments", status_code=status.HTTP_201_CREATED, summary="Add a segment manually")
def add_segment(dubbing_id: str, body: SegmentCreateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.dubbing.add_segment(
        dubbing_id, body.start, body.end, body.text, speaker=body.speaker, translated_text=body.translated_text
    )


@router.post("/jobs/{dubbing_id}/assign-voice", summary="Assign a voice profile to every segment of a speaker")
def assign_voice(dubbing_id: str, body: AssignVoiceRequest, app=Depends(get_services)) -> dict[str, Any]:
    count = app.dubbing.assign_voice(dubbing_id, body.speaker, body.voice_id, body.character_name)
    return {"updated_segments": count}


@router.patch("/segments/{segment_id}", summary="Correct a segment (speaker, text, translation, timing, emotion)")
def update_segment(segment_id: str, body: SegmentUpdateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.dubbing.update_segment(segment_id, **body.model_dump(exclude_none=True))


@router.delete("/segments/{segment_id}", summary="Delete a segment")
def delete_segment(segment_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.dubbing.delete_segment(segment_id)
    return {"deleted": segment_id}


@router.post("/segments/{segment_id}/generate", status_code=status.HTTP_202_ACCEPTED, summary="Synthesize one segment (job)")
def generate_segment(segment_id: str, model_id: str | None = None, auto_fit: bool = False, app=Depends(get_services)) -> JSONResponse:
    app.dubbing._segment(segment_id)
    job = app.jobs.create(
        "dubbing_segment",
        {"segment_id": segment_id},
        lambda ctx: app.dubbing.generate_segment(segment_id, model_id=model_id, auto_fit=auto_fit, ctx=ctx),
    )
    return JSONResponse(status_code=202, content=job)


@router.post("/jobs/{dubbing_id}/generate", status_code=status.HTTP_202_ACCEPTED, summary="Generate all segments (job)")
def generate_all(dubbing_id: str, body: DubbingGenerateRequest | None = None, app=Depends(get_services)) -> JSONResponse:
    job = app.dubbing.generate_all(dubbing_id, model_id=body.model_id if body else None, auto_fit=body.auto_fit if body else False)
    return JSONResponse(status_code=202, content=job)


@router.post("/jobs/{dubbing_id}/mix", summary="Build the mixed soundtrack (no export yet)")
def mix(
    dubbing_id: str,
    original_gain_db: float | None = -12.0,
    dialogue_gain_db: float = 0.0,
    app=Depends(get_services),
) -> dict[str, Any]:
    path = app.dubbing.mix(dubbing_id, original_gain_db=original_gain_db, dialogue_gain_db=dialogue_gain_db)
    return {"mix_path": str(path), "status": "mixed"}


@router.get("/jobs/{dubbing_id}/subtitles", summary="Generate subtitles (SRT or VTT)")
def get_subtitles(dubbing_id: str, fmt: str = "srt", use_translation: bool = True, app=Depends(get_services)) -> PlainTextResponse:
    content = app.dubbing.subtitles(dubbing_id, fmt="vtt" if fmt == "vtt" else "srt", use_translation=use_translation)
    media = "text/vtt" if fmt == "vtt" else "application/x-subrip"
    return PlainTextResponse(content, media_type=media)


@router.put("/jobs/{dubbing_id}/subtitles", summary="Save edited subtitles")
def put_subtitles(dubbing_id: str, body: SubtitlesUpdateRequest, app=Depends(get_services)) -> dict[str, Any]:
    path = app.dubbing.write_subtitles(dubbing_id, body.content, body.fmt)
    return {"saved": str(path), "fmt": body.fmt}


@router.post("/jobs/{dubbing_id}/export", status_code=status.HTTP_201_CREATED, summary="Mix, subtitle and export the dubbed media")
def export(dubbing_id: str, body: DubbingExportRequest | None = None, app=Depends(get_services)) -> dict[str, Any]:
    body = body or DubbingExportRequest()
    return app.dubbing.export(
        dubbing_id,
        original_gain_db=body.original_gain_db,
        include_subtitles=body.include_subtitles,
        audio_format=body.audio_format,
        filename=body.filename,
    )
