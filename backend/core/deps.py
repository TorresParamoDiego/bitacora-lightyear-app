"""Dependencias globales para la aplicación FastAPI."""

import logging
from concurrent.futures import Future
from hashlib import sha256
from threading import Lock
from time import perf_counter

from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from supabase_auth.errors import AuthApiError

from services.supabase_client import supabase

logger = logging.getLogger("uvicorn.error")
bearer = HTTPBearer(auto_error=False)


# Solo se comparten verificaciones en curso dentro del mismo proceso.
_inflight: dict[bytes, Future[str]] = {}
_lock = Lock()


def _elapsed(start: float) -> int:
    return round((perf_counter() - start) * 1000)


def get_current_user_id(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
) -> str:
    """Valida el token y obtiene el ID correspondiente en public.users."""
    if credentials is None or len(credentials.credentials.split()) != 1:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Se requiere un token Bearer válido.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    token = credentials.credentials.strip()
    key = sha256(token.encode()).digest()
    start = perf_counter()
    route = getattr(request.scope.get("route"), "path", "api")
    with _lock:
        pending = _inflight.get(key)
        leader = pending is None
        if pending is None:
            pending = Future()
            _inflight[key] = pending

    if not leader:
        try:
            return pending.result()
        except HTTPException as exc:
            raise HTTPException(
                status_code=exc.status_code, detail=exc.detail, headers=exc.headers
            ) from None
        finally:
            logger.info("Sesion | %s | compartida | espera_ms=%d", route, _elapsed(start))

    try:
        try:
            user_id = _verify_session(token, route)
        finally:
            with _lock:
                del _inflight[key]
    except BaseException as exc:
        pending.set_exception(exc)
        raise
    else:
        pending.set_result(user_id)
        return user_id


def _verify_session(token: str, route: str) -> str:
    start = perf_counter()
    try:
        user_response = supabase.auth.get_user(token)
    except AuthApiError as exc:
        if exc.status in (400, 401, 403):
            user_response = None
        else:
            logger.warning("Supabase Auth respondió con estado %s", exc.status)
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="No se pudo verificar la sesión en este momento.",
            ) from exc
    except Exception as exc:
        logger.warning("No se pudo consultar Supabase Auth (%s)", type(exc).__name__)
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="No se pudo verificar la sesión en este momento.",
        ) from exc
    finally:
        logger.info("Sesion | %s | auth_ms=%d", route, _elapsed(start))

    if not user_response or not user_response.user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token de autenticación inválido o expirado.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    start = perf_counter()
    try:
        response = (
            supabase.table("users")
            .select("id,is_active")
            .eq("auth_user_id", user_response.user.id)
            .limit(1)
            .execute()
        )
    except Exception as exc:
        logger.warning("No se pudo consultar el perfil (%s)", type(exc).__name__)
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="No se pudo consultar el perfil en este momento.",
        ) from exc
    finally:
        logger.info("Sesion | %s | perfil_ms=%d", route, _elapsed(start))

    if not response.data:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="La sesión no tiene un perfil asociado.",
        )

    profile = response.data[0]
    if profile.get("is_active") is False:
        raise HTTPException(status_code=403, detail="La cuenta está inactiva.")
    if profile.get("is_active") is not True or not profile.get("id"):
        raise HTTPException(status_code=503, detail="No se pudo validar el perfil.")
    return profile["id"]
