"""Suite local. No usar proyectos ni proveedores reales durante pytest."""
import os
from types import SimpleNamespace

import pytest

os.environ.update(SUPABASE_URL="http://127.0.0.1:1", SUPABASE_SECRET_KEY="offline-test",
                  GROQ_API_KEY="", PYTHON_DOTENV_DISABLED="1")


@pytest.fixture
def signed_in(monkeypatch):
    from main import app
    from core.deps import get_current_user_id
    from api import analysis
    monkeypatch.setitem(app.dependency_overrides, get_current_user_id, lambda: "user-123")
    monkeypatch.setattr(analysis, "measured", lambda user, kind, action, *args: action(*args))


@pytest.fixture
def offline_db(monkeypatch):
    from services import item_storage_service as storage

    class Records(list):
        pass

    rows = Records()
    rows.recordings = []

    class Query:
        def __init__(self, name):
            self.rows = {"items": rows, "recordings": rows.recordings}[name]

        def insert(self, records):
            self.rows.extend(records)
            return self

        def select(self, columns):
            return self

        def eq(self, column, value):
            self.rows = [r for r in self.rows if r[column] == value]
            return self

        def limit(self, n):
            self.rows = self.rows[:n]
            return self

        def order(self, *args, **kwargs):
            return self

        def execute(self):
            return SimpleNamespace(data=self.rows)

    monkeypatch.setattr(storage.supabase, "table", Query)
    monkeypatch.setattr(storage, "_load_user_type_defaults", lambda user: {})
    monkeypatch.setattr(storage, "sync_item_notification_schedules", lambda **kwargs: None)
    monkeypatch.setattr(storage, "_read_local_items", lambda: [])
    monkeypatch.setattr(storage, "_write_local_items", lambda rows: None)
    return rows
