"""Una fila por solicitud. No guarda audio, texto ni credenciales."""
from contextvars import ContextVar
from datetime import datetime, timezone
import logging
from uuid import uuid4

from services.supabase_client import supabase

_current = ContextVar("lightyear_usage", default=None)
logger = logging.getLogger("uvicorn.error")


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
