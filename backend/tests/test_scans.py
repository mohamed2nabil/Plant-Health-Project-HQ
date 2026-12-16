"""Cloud scan-history tests: CRUD, filters, validation and ownership."""

from datetime import datetime, timezone

from sqlalchemy import select

from app.db.models.scan_record import ScanRecord
from tests.conftest import bearer, register_and_get_token

SCANS_URL = "/api/v1/scans"


def assert_error(response, status_code: int, code: str):
    assert response.status_code == status_code, response.text
    body = response.json()
    assert body["success"] is False
    assert body["error"]["code"] == code
    assert body["error"]["message"]
    return body


def scan_payload(**overrides) -> dict:
    payload = {
        "crop_name": "Tomato",
        "disease_name": "Early Blight",
        "confidence": 0.84,
        "image_path": "/local/scans/leaf1.jpg",
        "diagnosis_result": {
            "disease_id": "tomato_early_blight",
            "top_predictions": [
                {"disease": "Early Blight", "confidence": 0.84},
                {"disease": "Septoria Leaf Spot", "confidence": 0.11},
            ],
        },
    }
    payload.update(overrides)
    return payload


def auth_user(client, **overrides):
    data = register_and_get_token(client, **overrides)
    return data["user"], bearer(data["access_token"])


def test_create_scan_stores_result_for_authenticated_owner(db_client):
    user, headers = auth_user(db_client)
    response = db_client.post(SCANS_URL, headers=headers, json=scan_payload())
    assert response.status_code == 201, response.text
    body = response.json()
    assert body["success"] is True
    data = body["data"]
    assert data["id"] == 1
    assert data["user_id"] == user["id"]
    assert data["crop_name"] == "Tomato"
    assert data["disease_name"] == "Early Blight"
    assert data["confidence"] == 0.84
    assert data["image_path"] == "/local/scans/leaf1.jpg"
    assert data["diagnosis_result"]["disease_id"] == "tomato_early_blight"
    assert len(data["diagnosis_result"]["top_predictions"]) == 2
    assert data["created_at"]

    with db_client.app.state.db_session_factory() as db:
        record = db.get(ScanRecord, 1)
        assert record is not None
        assert record.user_id == user["id"]
        assert record.diagnosis_result["disease_id"] == "tomato_early_blight"


def test_create_scan_allows_optional_image_and_diagnosis_result(db_client):
    user, headers = auth_user(db_client)
    response = db_client.post(
        SCANS_URL,
        headers=headers,
        json={
            "crop_name": "Potato",
            "disease_name": "healthy",
            "confidence": 1.0,
        },
    )
    assert response.status_code == 201, response.text
    data = response.json()["data"]
    assert data["user_id"] == user["id"]
    assert data["image_path"] is None
    assert data["diagnosis_result"] == {}


def test_create_scan_requires_registered_auth(db_client):
    response = db_client.post(SCANS_URL, json=scan_payload())
    assert_error(response, 401, "NOT_AUTHENTICATED")


def test_create_scan_cannot_choose_another_user_id(db_client):
    user, headers = auth_user(db_client)
    # Unknown/extra field including user_id is rejected by strict schema.
    assert_error(
        db_client.post(
            SCANS_URL, headers=headers, json=scan_payload(user_id=999)
        ),
        422,
        "VALIDATION_ERROR",
    )
    with db_client.app.state.db_session_factory() as db:
        assert db.scalar(select(ScanRecord)) is None


def test_create_scan_validation_errors(db_client):
    _, headers = auth_user(db_client)
    for payload in [
        scan_payload(confidence=-0.01),
        scan_payload(confidence=1.01),
        scan_payload(crop_name=""),
        scan_payload(crop_name="   "),
        scan_payload(disease_name=""),
        scan_payload(disease_name="x" * 121),
        scan_payload(image_path="x" * 1025),
        scan_payload(extra="nope"),
        {"crop_name": "Tomato"},
    ]:
        response = db_client.post(SCANS_URL, headers=headers, json=payload)
        assert_error(response, 422, "VALIDATION_ERROR")


def test_list_scans_only_own_and_newest_first(db_client):
    _, headers = auth_user(db_client)
    first = db_client.post(
        SCANS_URL, headers=headers, json=scan_payload(crop_name="Tomato")
    ).json()["data"]
    second = db_client.post(
        SCANS_URL, headers=headers, json=scan_payload(crop_name="Potato")
    ).json()["data"]

    response = db_client.get(SCANS_URL, headers=headers)
    assert response.status_code == 200, response.text
    data = response.json()["data"]
    assert data["total"] == 2
    assert [item["id"] for item in data["items"]] == [second["id"], first["id"]]
    assert data["limit"] == 20
    assert data["offset"] == 0

    # A second user sees an empty list and never the first user's records.
    _, other_headers = auth_user(
        db_client, email="other@example.com", full_name="Other Farmer"
    )
    other_list = db_client.get(SCANS_URL, headers=other_headers)
    assert other_list.status_code == 200
    assert other_list.json()["data"]["items"] == []
    assert other_list.json()["data"]["total"] == 0


def test_list_scans_pagination(db_client):
    _, headers = auth_user(db_client)
    for index in range(5):
        response = db_client.post(
            SCANS_URL,
            headers=headers,
            json=scan_payload(crop_name=f"Crop{index}"),
        )
        assert response.status_code == 201
    page1 = db_client.get(
        SCANS_URL, headers=headers, params={"limit": 2, "offset": 0}
    ).json()["data"]
    page2 = db_client.get(
        SCANS_URL, headers=headers, params={"limit": 2, "offset": 2}
    ).json()["data"]
    assert page1["total"] == 5 and page2["total"] == 5
    assert len(page1["items"]) == 2 and len(page2["items"]) == 2
    assert {i["id"] for i in page1["items"]}.isdisjoint(
        {i["id"] for i in page2["items"]}
    )
    assert_error(
        db_client.get(SCANS_URL, headers=headers, params={"limit": 0}),
        422,
        "VALIDATION_ERROR",
    )
    assert_error(
        db_client.get(SCANS_URL, headers=headers, params={"offset": -1}),
        422,
        "VALIDATION_ERROR",
    )


def test_list_scans_crop_and_date_filters(db_client):
    _, headers = auth_user(db_client)
    ids = {}
    for crop, day in [
        ("Tomato", 1),
        ("tomato", 10),
        ("Potato", 15),
    ]:
        response = db_client.post(
            SCANS_URL, headers=headers, json=scan_payload(crop_name=crop)
        )
        assert response.status_code == 201
        ids[day] = response.json()["data"]["id"]

    with db_client.app.state.db_session_factory() as db:
        for day, scan_id in ids.items():
            record = db.get(ScanRecord, scan_id)
            record.created_at = datetime(2026, 12, day, 12, 0, tzinfo=timezone.utc)
        db.commit()

    # Case-insensitive exact crop filter finds both tomato spellings.
    tomato = db_client.get(
        SCANS_URL, headers=headers, params={"crop": "TOMATO"}
    ).json()["data"]
    assert tomato["total"] == 2
    assert {i["crop_name"].lower() for i in tomato["items"]} == {"tomato"}

    # Date-only bounds are inclusive UTC days.
    ranged = db_client.get(
        SCANS_URL,
        headers=headers,
        params={"date_from": "2026-12-10", "date_to": "2026-12-12"},
    ).json()["data"]
    assert [i["id"] for i in ranged["items"]] == [ids[10]]

    datetime_bounds = db_client.get(
        SCANS_URL,
        headers=headers,
        params={
            "date_from": "2026-12-01T00:00:00Z",
            "date_to": "2026-12-15T23:59:59Z",
        },
    ).json()["data"]
    assert datetime_bounds["total"] == 3

    only_from = db_client.get(
        SCANS_URL, headers=headers, params={"date_from": "2026-12-15"}
    ).json()["data"]
    assert only_from["total"] == 1
    only_to = db_client.get(
        SCANS_URL, headers=headers, params={"date_to": "2026-12-01"}
    ).json()["data"]
    assert only_to["total"] == 1


def test_list_scans_invalid_date_filters(db_client):
    _, headers = auth_user(db_client)
    assert_error(
        db_client.get(
            SCANS_URL, headers=headers, params={"date_from": "not-a-date"}
        ),
        422,
        "VALIDATION_ERROR",
    )
    assert_error(
        db_client.get(
            SCANS_URL,
            headers=headers,
            params={"date_from": "2026-12-15", "date_to": "2026-12-01"},
        ),
        422,
        "VALIDATION_ERROR",
    )


def test_get_scan_owned_and_foreign_or_missing_returns_404(db_client):
    _, owner_headers = auth_user(db_client)
    scan = db_client.post(
        SCANS_URL, headers=owner_headers, json=scan_payload()
    ).json()["data"]

    own = db_client.get(f"{SCANS_URL}/{scan['id']}", headers=owner_headers)
    assert own.status_code == 200
    assert own.json()["data"]["id"] == scan["id"]

    _, other_headers = auth_user(
        db_client, email="intruder@example.com", full_name="Intruder"
    )
    # Another user's scan looks identical to a nonexistent scan (404).
    foreign = db_client.get(
        f"{SCANS_URL}/{scan['id']}", headers=other_headers
    )
    assert_error(foreign, 404, "SCAN_NOT_FOUND")
    missing = db_client.get(f"{SCANS_URL}/99999", headers=other_headers)
    assert_error(missing, 404, "SCAN_NOT_FOUND")


def test_delete_scan_owner_only(db_client):
    _, owner_headers = auth_user(db_client)
    scan = db_client.post(
        SCANS_URL, headers=owner_headers, json=scan_payload()
    ).json()["data"]
    _, other_headers = auth_user(
        db_client, email="intruder@example.com", full_name="Intruder"
    )

    blocked = db_client.delete(
        f"{SCANS_URL}/{scan['id']}", headers=other_headers
    )
    assert_error(blocked, 404, "SCAN_NOT_FOUND")
    # Still exists and is still owned by the original user.
    assert (
        db_client.get(f"{SCANS_URL}/{scan['id']}", headers=owner_headers).status_code
        == 200
    )

    deleted = db_client.delete(
        f"{SCANS_URL}/{scan['id']}", headers=owner_headers
    )
    assert deleted.status_code == 200, deleted.text
    assert deleted.json()["data"] == {"deleted": True, "id": scan["id"]}
    assert_error(
        db_client.get(f"{SCANS_URL}/{scan['id']}", headers=owner_headers),
        404,
        "SCAN_NOT_FOUND",
    )
    assert_error(
        db_client.delete(f"{SCANS_URL}/{scan['id']}", headers=owner_headers),
        404,
        "SCAN_NOT_FOUND",
    )


def test_sql_injection_like_strings_are_handled_as_data(db_client):
    _, headers = auth_user(db_client)
    tricky_crop = "Tomato'); DROP TABLE scan_records;--"
    created = db_client.post(
        SCANS_URL, headers=headers, json=scan_payload(crop_name=tricky_crop)
    )
    assert created.status_code == 201, created.text
    assert created.json()["data"]["crop_name"] == tricky_crop

    filtered = db_client.get(
        SCANS_URL, headers=headers, params={"crop": tricky_crop}
    )
    assert filtered.status_code == 200
    assert filtered.json()["data"]["total"] == 1

    # Table still exists and serves further requests.
    assert db_client.get(SCANS_URL, headers=headers).status_code == 200
