"""Esquemas Pydantic para el análisis de transcripciones y extracción de elementos."""

from typing import Any, Literal
from pydantic import BaseModel, Field


MAX_SERIES_OCCURRENCES = 16
MAX_SELECTED_SERIES = 8
MAX_SERIES_MINUTES = 5_256_000


ItemType = Literal["task", "reminder", "event"]
ItemPriority = Literal["high", "medium", "low"] | None
ItemStatus = Literal["pending", "completed", "cancelled"]


class ExtractedItem(BaseModel):
    """Representa un elemento extraído de una transcripción.

    Todos los campos deben estar presentes en cada elemento.
    """
    type: ItemType = Field(
        ...,
        description='Tipo de elemento: "task", "reminder" o "event".'
    )
    title: str = Field(
        ...,
        description="Título breve y descriptivo del elemento."
    )
    description: str = Field(
        ...,
        description="Detalles relevantes extraídos de la transcripción."
    )
    priority: ItemPriority = Field(
        default=None,
        description='Prioridad: "high", "medium", "low" o null.'
    )
    date: str | None = Field(
        default=None,
        description='Fecha en formato "YYYY-MM-DD" o null si no se identifica.'
    )
    time: str | None = Field(
        default=None,
        description='Hora en formato "HH:mm" o null si no se identifica.'
    )
    status: ItemStatus = Field(
        default="pending",
        description='Estado: "pending", "completed" o "cancelled".'
    )


class SeriesProposal(BaseModel):
    activity: ExtractedItem
    interval_minutes: int | None = None
    duration_minutes: int | None = None
    occurrences: int | None = None


class ConfirmedSeries(BaseModel):
    activity: ExtractedItem
    interval_minutes: int = Field(ge=1, le=MAX_SERIES_MINUTES)
    duration_minutes: int | None = Field(default=None, ge=1, le=MAX_SERIES_MINUTES)
    occurrences: int | None = Field(default=None, ge=1, le=1_000_000)
    continuation_reminder: bool = False


class AnalysisRequest(BaseModel):
    """Solicitud para analizar una transcripción."""
    text: str = Field(
        ...,
        min_length=1,
        description="Texto de la transcripción a analizar."
    )
    group_series: bool = False
    reference_date: str | None = Field(
        default=None,
        description='Fecha de referencia en formato "YYYY-MM-DD". Si se omite, se usa la fecha actual.'
    )


class AnalysisResponse(BaseModel):
    """Incluye actividades individuales y propuestas de series."""
    items: list[ExtractedItem] = Field(
        default_factory=list,
        description="Lista de elementos extraídos de la transcripción."
    )
    series: list[SeriesProposal] = Field(default_factory=list)


class SaveItemsRequest(BaseModel):
    """Solicitud para guardar elementos confirmados por el usuario."""
    items: list[ExtractedItem] = Field(
        ...,
        description="Lista de elementos confirmados para guardar."
    )
    series: list[ConfirmedSeries] = Field(default_factory=list, max_length=MAX_SELECTED_SERIES)
    user_id: str | None = Field(
        default=None,
        description="ID del usuario asociado en la base de datos (Supabase)."
    )
    recording_id: str | None = Field(
        default=None,
        description="ID opcional de la grabación original asociada."
    )
    transcript: str | None = Field(
        default=None,
        description="Texto transcrito para asociarlo a la grabación original."
    ) # <-- Agrega esta propiedad
    custom_offsets_by_index: dict[int, list[int]] | None = Field(
        default=None,
        description="Anticipaciones por índice de actividad. Una lista vacía desactiva sus avisos.",
    )
    simulate_error: bool = Field(
        default=False,
        description="Indicador para provocar un error simulado de almacenamiento (pruebas y validación)."
    )


class SaveTextNoteRequest(SaveItemsRequest):
    text: str = Field(min_length=1, max_length=50_000)


class SaveItemsResponse(BaseModel):
    """Respuesta tras guardar elementos confirmados."""
    saved_count: int = Field(
        ...,
        description="Número de elementos guardados correctamente."
    )
    items: list[dict[str, Any]] = Field(
        ...,
        description="Elementos guardados, incluidos sus IDs y relaciones."
    )
    message: str = Field(
        ...,
        description="Mensaje descriptivo del resultado."
    )
