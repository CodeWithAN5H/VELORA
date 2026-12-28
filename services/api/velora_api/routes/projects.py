"""Dialogue Studio routes: projects, scenes, characters, lines, generation and export."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, status
from fastapi.responses import JSONResponse

from ..deps import get_services
from ..schemas import (
    CharacterCreateRequest,
    LineCreateRequest,
    LineUpdateRequest,
    ProjectCreateRequest,
    SceneCreateRequest,
)

router = APIRouter(prefix="/v1", tags=["dialogue"])


@router.get("/projects", summary="List projects")
def list_projects(kind: str | None = None, app=Depends(get_services)) -> list[dict[str, Any]]:
    return app.projects.list_projects(kind=kind)


@router.post("/projects", status_code=status.HTTP_201_CREATED, summary="Create a project")
def create_project(body: ProjectCreateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.create_project(body.name, kind=body.kind, description=body.description)


@router.get("/projects/{project_id}", summary="Get a project with scenes and characters")
def get_project(project_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.get_project(project_id)


@router.patch("/projects/{project_id}", summary="Update a project")
def update_project(project_id: str, body: ProjectCreateRequest | None = None, name: str | None = None, description: str | None = None, app=Depends(get_services)) -> dict[str, Any]:
    fields: dict[str, Any] = {}
    if body is not None:
        fields["name"] = body.name
        fields["description"] = body.description
    if name is not None:
        fields["name"] = name
    if description is not None:
        fields["description"] = description
    return app.projects.update_project(project_id, **fields)


@router.delete("/projects/{project_id}", summary="Delete a project")
def delete_project(project_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.projects.delete_project(project_id)
    return {"deleted": project_id}


@router.post("/projects/{project_id}/scenes", status_code=status.HTTP_201_CREATED, summary="Create a scene")
def create_scene(project_id: str, body: SceneCreateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.create_scene(project_id, body.title)


@router.get("/scenes/{scene_id}", summary="Get a scene with lines")
def get_scene(scene_id: str, app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.get_scene(scene_id)


@router.delete("/scenes/{scene_id}", summary="Delete a scene")
def delete_scene(scene_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.projects.delete_scene(scene_id)
    return {"deleted": scene_id}


@router.post("/projects/{project_id}/characters", status_code=status.HTTP_201_CREATED, summary="Create a character")
def create_character(project_id: str, body: CharacterCreateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.create_character(project_id, body.name, voice_id=body.voice_id, notes=body.notes, color=body.color)


@router.patch("/characters/{character_id}", summary="Update a character (name, voice, color)")
def update_character(character_id: str, body: dict[str, Any], app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.update_character(character_id, **body)


@router.delete("/characters/{character_id}", summary="Delete a character")
def delete_character(character_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.projects.delete_character(character_id)
    return {"deleted": character_id}


@router.post("/scenes/{scene_id}/lines", status_code=status.HTTP_201_CREATED, summary="Add a dialogue line")
def add_line(scene_id: str, body: LineCreateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.add_line(
        scene_id,
        text=body.text,
        character_id=body.character_id,
        voice_id=body.voice_id,
        emotion=body.emotion,
        instruction=body.instruction,
    )


@router.patch("/lines/{line_id}", summary="Update a dialogue line")
def update_line(line_id: str, body: LineUpdateRequest, app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.update_line(line_id, **body.model_dump(exclude_none=True))


@router.delete("/lines/{line_id}", summary="Delete a dialogue line")
def delete_line(line_id: str, app=Depends(get_services)) -> dict[str, Any]:
    app.projects.delete_line(line_id)
    return {"deleted": line_id}


@router.post("/lines/{line_id}/generate", status_code=status.HTTP_202_ACCEPTED, summary="Generate one line (job)")
def generate_line(line_id: str, model_id: str | None = None, app=Depends(get_services)) -> JSONResponse:
    return JSONResponse(status_code=202, content=app.projects.generate_line(line_id, model_id=model_id))


@router.post("/scenes/{scene_id}/generate", status_code=status.HTTP_202_ACCEPTED, summary="Batch generate a scene (job)")
def generate_scene(scene_id: str, model_id: str | None = None, app=Depends(get_services)) -> JSONResponse:
    return JSONResponse(status_code=202, content=app.projects.batch_generate(scene_id, model_id=model_id))


@router.post("/scenes/{scene_id}/export", status_code=status.HTTP_201_CREATED, summary="Stitch and export a scene")
def export_scene(scene_id: str, gap_ms: float = 350.0, filename: str | None = None, app=Depends(get_services)) -> dict[str, Any]:
    return app.projects.stitch_scene(scene_id, gap_ms=gap_ms, filename=filename)
