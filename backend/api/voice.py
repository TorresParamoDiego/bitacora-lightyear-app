# backend/api/voice.py
"""Rutas HTTP relacionadas con notas de voz."""

import logging
from datetime import datetime
from typing import Annotated
from fastapi import Query
from uuid import UUID

from fastapi.responses import JSONResponse
from fastapi import APIRouter, Depends, File, UploadFile, status, HTTPException
from pydantic import BaseModel, Field
from services.supabase_client import supabase
from core.deps import get_current_user_id
from schemas.voice import VoiceNoteResponse
from services.audio_service import save_audio

logger = logging.getLogger("uvicorn.error")
router = APIRouter(prefix="/voice", tags=["Voice Notes"])


@router.post(
    "/upload",
    response_model=VoiceNoteResponse,
    status_code=status.HTTP_201_CREATED,
)
async def upload_voice(
    file: UploadFile = File(...),
    user_id: str = Depends(get_current_user_id),
):
    """Recibe un archivo de audio y lo almacena asociándolo al usuario autenticado."""
    audio_data = await save_audio(file, user_id)

    return VoiceNoteResponse(
        id=audio_data["id"],
        archivo_audio=audio_data["archivo_audio"],
        formato=audio_data["formato"],
        tamano_bytes=audio_data["tamano_bytes"],
        estado="recibido",
    )

def _after_cursor(query, cursor: str):
    stamp, separator, value = cursor.partition("|")
    try:
        if not separator:
            raise ValueError
        key = UUID(value)
        when = datetime.fromisoformat(stamp.replace("Z", "+00:00")).isoformat() if stamp else None
    except ValueError as exc:
        raise HTTPException(status_code=422, detail="Cursor de historial inválido.") from exc
    if when is None:
        return query.is_("created_at", "null").lt("id", str(key))
    return query.or_(
        f'created_at.lt."{when}",and(created_at.eq."{when}",id.lt.{key}),created_at.is.null'
    )


@router.get("/recordings")
def get_user_recordings(
    include_pending: bool = False,
    user_id: str = Depends(get_current_user_id),
    limit: Annotated[int | None, Query(ge=1, le=50)] = None,
    cursor: Annotated[str | None, Query(max_length=100)] = None,
):
    """Los clientes anteriores conservan su respuesta sin paginación."""
    if cursor is not None and limit is None:
        raise HTTPException(status_code=422, detail="Falta el tamaño de página.")
    try:
        query = (
            supabase.table("recordings")
            .select("id, original_filename, transcript, created_at, duration_seconds, source_kind")
            .eq("user_id", user_id)
            .order("created_at", desc=True, nullsfirst=False)
            .order("id", desc=True)
        )
        if cursor is not None:
            query = _after_cursor(query, cursor)
        if limit is not None:
            query = query.limit(limit + 1)
        rows = query.execute().data or []
        result = {"recordings": rows}
        if limit is not None:
            result["next_cursor"] = None
            if len(rows) > limit:
                rows = rows[:limit]
                last = rows[-1]
                result["next_cursor"] = f"{last.get('created_at') or ''}|{last['id']}"
                result["recordings"] = rows
        if not include_pending or cursor is not None:
            return result
        pending = (
            supabase.table("recording_deletion_pending")
            .select("recording_id, queued_at")
            .eq("user_id", user_id)
            .order("queued_at", desc=True)
            .execute()
        )
        pending_ids = {entry["recording_id"] for entry in (pending.data or [])}
        active = [row for row in rows if row["id"] not in pending_ids]
        retries = [
            {"id": row["recording_id"], "deletion_pending": True}
            for row in (pending.data or [])
        ]
        result["recordings"] = retries + active
        return result
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=500, detail="Error al obtener las grabaciones") from exc


@router.get("/recordings/{recording_id}/deletion-preview")
def get_recording_deletion_preview(
    recording_id: UUID, user_id: str = Depends(get_current_user_id)
):
    try:
        preview = supabase.rpc(
            "preview_recording_deletion",
            {"p_user_id": user_id, "p_recording_id": str(recording_id)},
        ).execute().data
    except Exception as exc:
        raise HTTPException(status_code=503, detail="No se pudo consultar la nota.") from exc
    if preview is None:
        raise HTTPException(status_code=404, detail="No se encontró la grabación.")
    return preview


@router.delete("/recordings/{recording_id}")
def delete_recording(
    recording_id: UUID,
    delete_activities: bool = False,
    expected_activities: int | None = None,
    expected_notices: int | None = None,
    user_id: str = Depends(get_current_user_id),
):
    if delete_activities and (
        expected_activities is None or expected_notices is None
        or expected_activities < 0 or expected_notices < 0
    ):
        raise HTTPException(status_code=422, detail="Confirma las cantidades antes de borrar todo.")
    try:
        prepared = supabase.rpc(
            "prepare_recording_deletion",
            {
                "p_user_id": user_id,
                "p_recording_id": str(recording_id),
                "p_delete_activities": delete_activities,
                "p_expected_activities": expected_activities,
                "p_expected_notices": expected_notices,
            },
        ).execute().data
    except Exception as exc:
        raise HTTPException(status_code=503, detail="No se pudo confirmar el borrado.") from exc

    if not isinstance(prepared, dict):
        raise HTTPException(status_code=503, detail="No se pudo confirmar el borrado.")
    if prepared["status"] == "deleted":
        return {"completed": True, "deleted_item_ids": prepared["deleted_item_ids"]}
    if prepared["status"] == "missing":
        raise HTTPException(status_code=404, detail="No se encontró la grabación.")
    if prepared["status"] == "changed":
        raise HTTPException(status_code=409, detail="Las cantidades cambiaron. Revisa de nuevo.")
    if prepared["status"] != "pending" or prepared["storage_path"] != str(recording_id):
        raise HTTPException(status_code=422, detail="No se pudo verificar la ruta del audio.")

    ids = prepared["deleted_item_ids"]
    try:
        supabase.storage.from_("audios").remove([prepared["storage_path"]])
        (
            supabase.table("recording_deletion_pending")
            .delete()
            .eq("recording_id", str(recording_id))
            .eq("user_id", user_id)
            .execute()
        )
    except Exception:
        logger.exception("No se pudo terminar el borrado de audio en Storage")
        return JSONResponse(
            {"completed": False, "deleted_item_ids": ids},
            status_code=202,
        )

    return {"completed": True, "deleted_item_ids": ids}


class TranscriptUpdate(BaseModel):
    transcript: str = Field(max_length=50_000)


@router.patch("/recordings/{recording_id}/transcript")
def update_recording_transcript(
    recording_id: UUID,
    request: TranscriptUpdate,
    user_id: str = Depends(get_current_user_id),
):
    """Actualiza únicamente el texto de una grabación del usuario."""
    transcript = request.transcript.strip()
    if not transcript:
        raise HTTPException(status_code=422, detail="Escribe una transcripción.")
    try:
        result = (
            supabase.table("recordings")
            .update({"transcript": transcript})
            .eq("id", str(recording_id))
            .eq("user_id", user_id)
            .execute()
        )
    except Exception as exc:
        raise HTTPException(
            status_code=503, detail="No se pudo confirmar el guardado."
        ) from exc
    if not result.data:
        raise HTTPException(status_code=404, detail="No se encontró la grabación.")
    return {"transcript": result.data[0]["transcript"]}


@router.get("/recordings/{recording_id}/audio-url")
def get_recording_audio_url(
    recording_id: UUID, user_id: str = Depends(get_current_user_id)
):
    """Firma el audio privado de una grabación que pertenece a la sesión."""
    try:
        result = (
            supabase.table("recordings")
            .select("storage_bucket, storage_path")
            .eq("id", str(recording_id))
            .eq("user_id", user_id)
            .limit(1)
            .execute()
        )
        if not result.data or not result.data[0].get("storage_path"):
            raise HTTPException(status_code=404, detail="No se encontró la grabación.")

        recording = result.data[0]
        bucket = recording.get("storage_bucket") or "audios"
        if bucket != "audios":
            raise HTTPException(status_code=404, detail="No se encontró el audio.")

        signed = supabase.storage.from_(bucket).create_signed_url(
            recording["storage_path"], 300
        )
        url = signed.get("signedURL") or signed.get("signedUrl")
        if not isinstance(url, str) or not url:
            raise ValueError("Storage no devolvio un enlace firmado.")
        return JSONResponse({"url": url}, headers={"Cache-Control": "no-store"})
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(
            status_code=503, detail="El audio no está disponible en este momento."
        ) from exc
