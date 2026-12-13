# backend/api/analysis.py
"""Router para el análisis automático de transcripciones y persistencia de elementos."""

import logging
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
)
from services.analysis_service import analyze_transcription, analyze_grouped_transcription
from services.recurring_series import expand_confirmed_series
from services.audio_service import delete_audio, save_audio
from services.item_storage_service import save_items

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
            analyze_grouped_transcription if request.group_series else analyze_transcription,
            request.text,
            request.reference_date,
        )
        return AnalysisResponse(**result)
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
    "/items/with-audio",
    response_model=SaveItemsResponse,
    status_code=status.HTTP_201_CREATED,
)
async def create_items_with_audio(
    items: str = Form(...),
    audio: UploadFile = File(...),
    user_id: str = Depends(get_current_user_id),
) -> SaveItemsResponse:
    try:
        try:
            request = SaveItemsRequest.model_validate_json(items)
        except ValidationError as exc:
            raise HTTPException(status_code=422, detail=exc.errors()) from exc

        confirmed_items, offsets = _confirmed_items(request)
        transcript = (request.transcript or "").strip() or None
        audio_data = await save_audio(audio, user_id, transcript=transcript)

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