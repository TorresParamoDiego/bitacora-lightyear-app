# backend/api/analysis.py
"""Router para el análisis automático de transcripciones y persistencia de elementos."""

import logging
from uuid import uuid4
from datetime import date, datetime
from zoneinfo import ZoneInfo
from services.usage_meter import measured
from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status
from fastapi.concurrency import run_in_threadpool
from pydantic import ValidationError

from core.deps import get_current_user_id
from schemas.analysis import (
    AnalysisRequest,
    AnalysisResponse,
    ExtractedItem,
    SaveItemsRequest,
    SaveItemsResponse,
    SaveTextNoteRequest,
)
from services.analysis_service import analyze_transcription, analyze_grouped_transcription
from services.recurring_series import expand_confirmed_series
from services.audio_service import delete_audio, save_audio
from services.item_storage_service import save_items
from services.supabase_client import supabase

logger = logging.getLogger("uvicorn.error")

router = APIRouter(prefix="/api", tags=["US3 - Análisis y Extracción"])


@router.post(
    "/analysis",
    response_model=AnalysisResponse,
    status_code=status.HTTP_200_OK,
)
async def analyze_text(
    request: AnalysisRequest,
    _user_id: str = Depends(get_current_user_id),
) -> AnalysisResponse:
    try:
        result = await run_in_threadpool(
            measured, _user_id, "analysis",
            analyze_grouped_transcription if request.group_series else analyze_transcription,
            request.text,
            request.reference_date,
        )
        return AnalysisResponse(**result)
    except HTTPException:
        raise
    except Exception as exc:
        logger.exception("Error al analizar transcripción: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Error interno al procesar el análisis de la transcripción.",
        ) from exc


def _confirmed_items(
    request: SaveItemsRequest,
) -> tuple[list[ExtractedItem], dict[int, list[int]]]:
    items = list(request.items)
    offsets = dict(request.custom_offsets_by_index or {})
    for series in request.series:
        items.extend(expand_confirmed_series(series))
        if series.continuation_reminder:
            offsets[len(items) - 1] = [0]
    return items, offsets


@router.post(
    "/items",
    response_model=SaveItemsResponse,
    status_code=status.HTTP_201_CREATED,
)
async def create_items(
    request: SaveItemsRequest,
    user_id: str = Depends(get_current_user_id),
) -> SaveItemsResponse:
    try:
        confirmed_items, offsets = _confirmed_items(request)
        count, saved = await run_in_threadpool(
            save_items,
            confirmed_items,
            user_id,
            request.recording_id,
            simulate_error=request.simulate_error,
            custom_offsets_by_index=offsets,
        )
        return SaveItemsResponse(
            saved_count=count,
            items=saved,
            message=f"Se guardaron {count} elementos correctamente.",
        )
    except HTTPException:
        raise
    except RuntimeError as exc:
        logger.warning("Error controlado al guardar elementos: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=str(exc),
        ) from exc
    except Exception as exc:
        logger.exception("Error al guardar elementos: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="No se pudieron guardar los elementos confirmados.",
        ) from exc


@router.post(
    "/items/with-text",
    response_model=SaveItemsResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_items_with_text(
    request: SaveTextNoteRequest,
    user_id: str = Depends(get_current_user_id),
) -> SaveItemsResponse:
    text = request.text.strip()
    if not text:
        raise HTTPException(status_code=422, detail="Escribe un texto para guardar.")
    # Valida la selección antes de crear la nota.
    items, offsets = _confirmed_items(request)
    note_id = str(uuid4())
    try:
        supabase.table("recordings").insert({
            "id": note_id,
            "user_id": user_id,
            "source_kind": "text",
            "transcript": text,
            "storage_path": None,
            "analysis_status": "completed" if items else "pending",
        }).execute()
        count, saved = save_items(
            items,
            user_id,
            note_id,
            simulate_error=request.simulate_error,
            custom_offsets_by_index=offsets,
        )
    except Exception as exc:
        try:
            # El UUID es de esta petición. También cubre una inserción con respuesta perdida.
            supabase.table("recordings").delete().eq("id", note_id).eq("user_id", user_id).execute()
        except Exception:
            logger.exception("No se pudo limpiar la nota escrita después de un fallo")
        logger.exception("No se pudo guardar la nota escrita")
        raise HTTPException(
            status_code=503,
            detail="No se pudo confirmar el guardado de la nota escrita.",
        ) from exc

    return SaveItemsResponse(
        saved_count=count,
        items=saved,
        message=f"Nota escrita guardada con {count} actividades." if count else "Nota escrita guardada.",
    )


@router.post(
    "/items/with-audio",
    response_model=SaveItemsResponse,
    status_code=status.HTTP_201_CREATED,
)
async def create_items_with_audio(
    items: str = Form(...),
    audio: UploadFile = File(...),
    duration_seconds: int | None = Form(None, ge=1, le=180),
    user_id: str = Depends(get_current_user_id),
) -> SaveItemsResponse:
    try:
        try:
            request = SaveItemsRequest.model_validate_json(items)
        except ValidationError as exc:
            raise HTTPException(status_code=422, detail=exc.errors()) from exc

        confirmed_items, offsets = _confirmed_items(request)
        transcript = (request.transcript or "").strip() or None
        audio_data = await save_audio(
            audio, user_id, transcript=transcript, duration_seconds=duration_seconds
        )

        try:
            count, saved = await run_in_threadpool(
                save_items,
                confirmed_items,
                user_id,
                audio_data["id"],
                simulate_error=request.simulate_error,
                custom_offsets_by_index=offsets,
            )
        except Exception:
            try:
                await delete_audio(audio_data["id"])
            except Exception:
                logger.exception("No se pudo limpiar el audio tras fallar el guardado")
            raise

        return SaveItemsResponse(
            saved_count=count,
            items=saved,
            message=(
                f"Se guardaron el audio y {count} actividades."
                if count else "Se guardó la nota de voz."
            ),
        )
    except HTTPException:
        raise
    except Exception as exc:
        logger.exception("Error al guardar la nota de voz: %s", exc)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="No se pudieron guardar el audio y las actividades.",
        ) from exc

@router.get("/usage")
def usage_summary(
    month: str | None = None,
    user_id: str = Depends(get_current_user_id),
):
    """Resumen de la cuenta autenticada. Mes local en formato YYYY-MM."""
    current = datetime.now(ZoneInfo("America/Mexico_City")).date().replace(day=1)
    try:
        selected = current if month is None else date.fromisoformat(month + "-01")
        if selected > current or (month is not None and selected.isoformat()[:7] != month):
            raise ValueError
    except ValueError:
        raise HTTPException(422, "Usa AAAA-MM y elige el mes actual o uno anterior.") from None
    try:
        result = supabase.rpc("ly_monthly_usage", {
            "p_user": str(user_id), "p_month": selected.isoformat(),
        }).execute().data
        if not isinstance(result, dict):
            raise ValueError
        return result
    except Exception:
        raise HTTPException(503, "No pudimos consultar tu consumo. Intenta más tarde.") from None


@router.get("/plan")
def account_plan(user_id: str = Depends(get_current_user_id)):
    """Plan vigente y consumo actual de la sesión. Sin cambios de suscripción."""
    try:
        result = supabase.rpc("ly_account_plan", {"p_user": str(user_id)}).execute().data
        if not isinstance(result, dict) or not result.get("codigo"):
            raise ValueError
        return result
    except Exception:
        raise HTTPException(
            503, "No pudimos consultar tu plan. Intenta más tarde."
        ) from None
