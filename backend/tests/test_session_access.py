from types import SimpleNamespace
from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient
from supabase_auth.errors import AuthApiError

from api import items
from core import deps
from main import app

client = TestClient(app)
headers = {"Authorization": "Bearer session-test"}


@pytest.fixture
def provider(monkeypatch):
    db = MagicMock()
    db.auth.get_user.return_value = SimpleNamespace(user=SimpleNamespace(id="auth-id"))
    query = db.table.return_value
    query.select.return_value = query.eq.return_value = query.limit.return_value = query
    query.execute.return_value.data = [{"id": "profile-id", "is_active": True}]
    monkeypatch.setattr(deps, "supabase", db)
    monkeypatch.setattr(items, "list_items", MagicMock(return_value=[]))
    return db


@pytest.mark.parametrize("value", [None, "Basic invalid", "Bearer a b", "Bearer "])
def test_missing_or_malformed(value, provider):
    response = client.get("/api/items", headers={"Authorization": value} if value else {})
    assert response.status_code == 401
    assert response.headers["www-authenticate"] == "Bearer"
    provider.auth.get_user.assert_not_called()


@pytest.mark.parametrize("code,expected", [(401, 401), (403, 401), (500, 503)])
def test_auth_provider_error(code, expected, provider):
    provider.auth.get_user.side_effect = AuthApiError("private", status=code, code="test")
    response = client.get("/api/items", headers=headers)
    assert response.status_code == expected
    assert "private" not in response.text
    provider.table.assert_not_called()


@pytest.mark.parametrize("rows,expected", [
    ([], 403), ([{"id": "profile-id", "is_active": False}], 403),
    ([{"id": "profile-id"}], 503), ([{"id": "profile-id", "is_active": "false"}], 503),
    ([{"is_active": True}], 503),
])
def test_unavailable_profile(rows, expected, provider):
    provider.table.return_value.execute.return_value.data = rows
    assert client.get("/api/items", headers=headers).status_code == expected
    items.list_items.assert_not_called()


def test_profile_outage(provider):
    provider.table.return_value.execute.side_effect = TimeoutError("private")
    response = client.get("/api/items", headers=headers)
    assert response.status_code == 503 and "private" not in response.text


def test_active_then_disabled(provider):
    assert client.get("/api/items", headers=headers).status_code == 200
    provider.table.assert_called_with("users")
    query = provider.table.return_value
    query.select.assert_called_with("id,is_active")
    query.eq.assert_called_with("auth_user_id", "auth-id")
    query.execute.return_value.data[0]["is_active"] = False
    assert client.get("/api/items", headers=headers).status_code == 403
    items.list_items.assert_called_once_with(user_id="profile-id", recording_id=None)


def test_registration_validation_private():
    payload = {"email":"test@example.com", "password":"xYz12", "full_name":"   "}
    response = client.post("/api/auth/register", json=payload)
    assert response.status_code == 422 and payload["password"] not in response.text
    assert {e["loc"][-1] for e in response.json()["detail"]} == {"full_name", "password"}


def test_protected_api_routes_unique():
    from fastapi.routing import APIRoute
    from api import analysis, voice, transcription
    seen = set()
    for module in (analysis, items, voice, transcription):
        for route in module.router.routes:
            assert isinstance(route, APIRoute)
            assert any(d.call is deps.get_current_user_id for d in route.dependant.dependencies)
            for method in route.methods:
                key = method, route.path
                assert key not in seen
                seen.add(key)
    assert ("POST", "/api/items") in seen


def test_save_uses_session_not_payload(signed_in, offline_db):
    response = client.post("/api/items", json={
        "user_id": "other", "simulate_error": True,
        "items": [{"type": "task", "title": "Prueba", "description": ""}],
    })
    assert response.status_code == 201
    assert offline_db[0]["user_id"] == "user-123"
