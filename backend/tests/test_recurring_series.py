import datetime as dt
import unittest
from unittest.mock import patch

from fastapi import HTTPException
from pydantic import ValidationError

from schemas.analysis import ConfirmedSeries, ExtractedItem, SaveItemsRequest
from services import analysis_service
from services.recurring_series import expand_confirmed_series


class RecurringSeriesTest(unittest.TestCase):
    now = dt.datetime.fromisoformat("2026-12-14T05:58:00+00:00")

    def analyze(self, text):
        with patch.object(analysis_service, "_analyze_with_groq", return_value=None):
            return analysis_service.analyze_grouped_transcription(text, now_dt=self.now)

    def test_separates_individual_activity_from_series(self):
        result = self.analyze(
            "Tomar la medicina desde el lunes a las ocho de la mañana cada 8 horas durante 3 días "
            "y debo entregar el reporte mañana a las 10 de la mañana"
        )
        self.assertEqual(len(result["items"]), 1)
        self.assertIn("reporte", result["items"][0].title.lower())
        self.assertEqual(len(result["series"]), 1)
        proposal = result["series"][0]
        self.assertEqual(proposal.interval_minutes, 480)
        self.assertEqual(proposal.duration_minutes, 4320)
        self.assertEqual((proposal.activity.date, proposal.activity.time), ("2026-12-14", "08:00"))
        items = expand_confirmed_series(ConfirmedSeries(**proposal.model_dump()))
        self.assertEqual(len(items), 9)
        self.assertEqual((items[0].date, items[0].time), ("2026-12-14", "08:00"))
        self.assertEqual((items[-1].date, items[-1].time), ("2026-12-17", "00:00"))

    def test_subminute_interval_requires_editing(self):
        result = self.analyze("Regar cada segundo por 100 días")
        self.assertEqual(result["items"], [])
        self.assertEqual(len(result["series"]), 1)
        proposal = result["series"][0]
        self.assertIsNone(proposal.interval_minutes)
        self.assertIsNone(proposal.activity.time)
        self.assertEqual(proposal.duration_minutes, 144000)
        with self.assertRaises(ValidationError):
            ConfirmedSeries(**proposal.model_dump())

    def test_caps_the_batch_and_optionally_adds_a_reminder(self):
        item = ExtractedItem(type="task", title="Revisar", description="", date="2026-12-14", time="23:59")
        selection = ConfirmedSeries(activity=item, interval_minutes=1, occurrences=1_000_000)
        self.assertEqual(len(expand_confirmed_series(selection)), 16)
        selected = selection.model_copy(update={"continuation_reminder": True})
        expanded = expand_confirmed_series(selected)
        self.assertEqual(len(expanded), 17)
        self.assertEqual((expanded[15].date, expanded[15].time), ("2026-12-15", "00:14"))
        self.assertEqual((expanded[16].type, expanded[16].time), ("reminder", "00:15"))
        with self.assertRaises(ValidationError):
            SaveItemsRequest(items=[], series=[selected] * 9)

    def test_requires_one_end_condition_and_start_time(self):
        item = ExtractedItem(type="task", title="Revisar", description="", date="2026-12-14")
        with self.assertRaises(HTTPException):
            expand_confirmed_series(ConfirmedSeries(activity=item, interval_minutes=60, occurrences=2))
        item = item.model_copy(update={"time": "08:00"})
        with self.assertRaises(HTTPException):
            expand_confirmed_series(
                ConfirmedSeries(activity=item, interval_minutes=60, occurrences=2, duration_minutes=180)
            )

    def test_ordinary_event_duration_is_not_a_series(self):
        result = self.analyze("Cita con Ana mañana a las 10 durante una hora")
        self.assertEqual(len(result["items"]), 1)
        self.assertEqual(result["series"], [])

    def test_end_date_is_not_treated_as_start_date(self):
        result = self.analyze("Recordatorio: regar las plantas cada día hasta el viernes")
        proposal = result["series"][0]
        self.assertIsNone(proposal.activity.date)
        self.assertIsNone(proposal.duration_minutes)
