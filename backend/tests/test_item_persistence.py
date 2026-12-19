import json
from types import SimpleNamespace

from fastapi.testclient import TestClient

from api import analysis as analysis_api
from main import app
from schemas.analysis import ExtractedItem
from services import item_storage_service

client = TestClient(app)


def test_save_items_persists_user_and_bucket_audio_id(offline_db):
    saved_records = offline_db
    from uuid import uuid4
    recording_id = str(uuid4())
    offline_db.recordings.append({"id": recording_id, "user_id": "user-123"})

    count, result = item_storage_service.save_items(
        [ExtractedItem(type="task", title="Enviar reporte", description="")],
        user_id="user-123",
        recording_id=recording_id,
    )

    assert count == 1
    assert result[0]["user_id"] == "user-123"
    assert result[0]["recording_id"] == recording_id
    assert saved_records == result


def test_save_with_audio_stores_bucket_id_in_inserted_items(monkeypatch, signed_in):
    audio_id = "audio-object-id"

    async def fake_save_audio(_file, _user_id=None, **kwargs):
        return {"id": audio_id}

    inserted = []

    def fake_save_items(items, user_id, recording_id, **kwargs):
        inserted.extend(
            {
                "id": "item-id",
                "user_id": user_id,
                "recording_id": recording_id,
                **item.model_dump(),
            }
            for item in items
        )
        return len(inserted), inserted

    monkeypatch.setattr(analysis_api, "save_audio", fake_save_audio)
    monkeypatch.setattr(analysis_api, "save_items", fake_save_items)

    response = client.post(
        "/api/items/with-audio",
        data={
            "items": json.dumps(
                {
                    "items": [
                        {
                            "type": "task",
                            "title": "Enviar reporte",
                            "description": "Reporte final",
                            "priority": "high",
                            "date": "2026-10-15",
                            "time": "09:00",
                            "status": "pending",
                        }
                    ]
                }
            )
        },
        files={"audio": ("recording.aac", b"audio", "audio/aac")},
    )

    assert response.status_code == 201
    assert inserted[0]["recording_id"] == audio_id
    assert response.json()["items"][0]["recording_id"] == audio_id


def test_failed_item_insert_removes_uploaded_audio(monkeypatch, signed_in):
    removed_ids = []

    async def fake_save_audio(_file, _user_id=None, **kwargs):
        return {"id": "orphan-candidate"}

    def fail_save_items(_items, _user_id, _recording_id, **kwargs):
        raise RuntimeError("database unavailable")

    monkeypatch.setattr(analysis_api, "save_audio", fake_save_audio)
    monkeypatch.setattr(analysis_api, "save_items", fail_save_items)
    async def remove(audio_id):
        removed_ids.append(audio_id)

    monkeypatch.setattr(analysis_api, "delete_audio", remove)

    response = client.post(
        "/api/items/with-audio",
        data={"items": json.dumps({"items": [{"type": "task", "title": "Test", "description": ""}]})},
        files={"audio": ("recording.aac", b"audio", "audio/aac")},
    )

    assert response.status_code == 500
    assert removed_ids == ["orphan-candidate"]
