"""Router independiente para US2. Registrar en backend/main.py."""
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from fastapi.concurrency import run_in_threadpool

from services.usage_meter import measured
from core.deps import get_current_user_id
from schemas.transcription import TranscriptionResponse
from services.transcription_service import transcribe_bytes

router = APIRouter(prefix="/api/transcriptions", tags=["US2 - Transcripción"])
import logging
logger = logging.getLogger("uvicorn.error")

@router.post("", response_model=TranscriptionResponse)
async def transcribe_audio(
    audio: UploadFile = File(...),
    _user_id: str = Depends(get_current_user_id),
) -> TranscriptionResponse:
    filename = audio.filename or "audio.webm"
    try:
        content = await audio.read(25 * 1024 * 1024 + 1)
        result = await run_in_threadpool(measured, _user_id, "transcription", transcribe_bytes, content, filename)
        return TranscriptionResponse(**result)
    except HTTPException:
        raise
    except ValueError as exc:
        message = str(exc)
        status = 413 if "25 MB" in message else 400
        raise HTTPException(status_code=status, detail=message) from exc
    except Exception as exc:
        logger.exception("Fallo de transcripción")
        raise HTTPException(
            status_code=503,
            detail="No se pudo transcribir el audio. Comprueba el servicio y vuelve a intentarlo.",
        ) from exc
    finally:
        await audio.close()
