"""Dependencias globales para la aplicación FastAPI."""

import logging

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from supabase_auth.errors import AuthApiError

from services.supabase_client import supabase

logger = logging.getLogger("uvicorn.error")
bearer = HTTPBearer(auto_error=False)


def get_current_user_id(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
) -> str:
    """Valida el token y obtiene el ID correspondiente en public.users."""
    if credentials is None or len(credentials.credentials.split()) != 1:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Se requiere un token Bearer válido.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    try:
        user_response = supabase.auth.get_user(credentials.credentials.strip())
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

    if not user_response or not user_response.user:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token de autenticación inválido o expirado.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    try:
        response = (
            supabase.table("users")
            .select("id")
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

    if not response.data:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="La sesión no tiene un perfil asociado.",
        )

    return response.data[0]["id"]
