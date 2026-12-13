"""Materializa series confirmadas con un límite fijo por serie."""

from datetime import date, datetime, time, timedelta

from fastapi import HTTPException

from schemas.analysis import (
    ConfirmedSeries,
    ExtractedItem,
    MAX_SERIES_OCCURRENCES,
)


def expand_confirmed_series(series: ConfirmedSeries) -> list[ExtractedItem]:
    try:
        if (series.duration_minutes is None) == (series.occurrences is None):
            raise ValueError("Elige duración o número de actividades.")
        activity = series.activity
        if not activity.date or not activity.time or not activity.title.strip():
            raise ValueError("Indica el título, la fecha y la hora de inicio.")
        clock = time.fromisoformat(activity.time)
        if clock.tzinfo is not None or clock.second or clock.microsecond:
            raise ValueError("Usa una hora de Ciudad de México con precisión de minutos.")

        start = datetime.combine(date.fromisoformat(activity.date), clock)
        requested = series.occurrences
        if requested is None:
            requested = (series.duration_minutes - 1) // series.interval_minutes + 1
        count = min(requested, MAX_SERIES_OCCURRENCES)
        step = timedelta(minutes=series.interval_minutes)

        items = []
        for index in range(count):
            at = start + index * step
            items.append(activity.model_copy(update={
                "title": f"{activity.title} ({index + 1}/{count})",
                "date": at.date().isoformat(),
                "time": at.strftime("%H:%M"),
                "status": "pending",
            }))

        if series.continuation_reminder:
            at = start + count * step
            items.append(ExtractedItem(
                type="reminder",
                title=f"Revisar si necesitas continuar: {activity.title}",
                description="Revisa si necesitas crear más actividades de esta serie.",
                date=at.date().isoformat(),
                time=at.strftime("%H:%M"),
            ))
        return items
    except OverflowError as exc:
        raise HTTPException(status_code=422, detail="El horario de la serie queda fuera de rango.") from exc
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
