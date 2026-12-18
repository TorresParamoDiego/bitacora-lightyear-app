"""Una fila por solicitud. No guarda audio, texto ni credenciales."""
from contextvars import ContextVar
from datetime import datetime, timezone
import logging
from uuid import uuid4
from fastapi import HTTPException

from services.supabase_client import supabase

_current = ContextVar("lightyear_usage", default=None)
logger = logging.getLogger("uvicorn.error")


MESSAGES = {
    "storage": "Esta grabación supera el espacio disponible. Puedes liberar espacio desde Historial.",
    "analysis": "Agotaste los análisis de IA de este mes. Puedes guardar la nota o crear actividades manualmente.",
    "transcription": "Esta grabación supera los minutos disponibles del mes. Puedes guardar el audio o escribir tu nota.",
}


def reserve(user, operation, kind, amount):
    try:
        result = supabase.rpc("ly_reserve", {
            "p_user": str(user), "p_id": operation, "p_kind": kind, "p_amount": amount
        }).execute().data
        status = result["status"]
        if status == "off":
            return None
        if status == "ok":
            return result["start"]
        if status == "limit":
            raise HTTPException(429, MESSAGES[kind], headers={"X-Lightyear-Limit": kind})
        if status == "busy":
            raise HTTPException(429, "Hay otra operación en curso. Espera un momento y vuelve a intentarlo.")
    except HTTPException:
        raise
    except Exception as exc:
        logger.warning("No se pudo verificar cuota | %s | %s", kind, type(exc).__name__)
    raise HTTPException(503, "No pudimos consultar tu plan. Intenta nuevamente en unos momentos.")


def before_provider(amount=1):
    row = _current.get()
    if row is None:
        raise RuntimeError("Se requiere una operación medida")
    start = reserve(row["user_id"], row["id"], row["kind"], amount)
    if start:
        row["started_at"] = start


def release_upload(user, operation):
    try:
        supabase.rpc("ly_release_upload", {"p_user": str(user), "p_id": operation}).execute()
    except Exception:
        logger.warning("La reserva de carga quedará pendiente hasta su vencimiento")


def provider_response(*, audio_ms=0, usage=None):
    row = _current.get()
    if row is None:
        return
    row["ai_responses"] += 1
    row["audio_ms"] += audio_ms
    for source, target in (("prompt_tokens", "input_tokens"), ("completion_tokens", "output_tokens")):
        value = getattr(usage, source, None)
        if isinstance(value, int) and value > 0:
            row[target] += value


def measured(user_id, kind, action, *args):
    row = dict(id=str(uuid4()), user_id=str(user_id), kind=kind,
               started_at=datetime.now(timezone.utc).isoformat(), success=False,
               ai_responses=0, audio_ms=0, input_tokens=0, output_tokens=0)
    token = _current.set(row)
    try:
        result = action(*args)
        row["success"] = True
        return result
    finally:
        _current.reset(token)
        for attempt in range(2):
            try:
                supabase.table("ly_usage_events").upsert(
                    row, on_conflict="id", ignore_duplicates=True
                ).execute()
                break
            except Exception as exc:
                if attempt:
                    logger.warning("Consumo sin confirmar | %s | %s | %s",
                                   kind, row["id"], type(exc).__name__)
