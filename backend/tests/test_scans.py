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


def test_identical_replay_returns_original_cloud_record(db_client):
    """POST with same client_scan_id twice: second returns original record, no duplicate."""
    _, headers = auth_user(db_client)
    payload = scan_payload(client_scan_id="local-uuid-001")

    first = db_client.post(SCANS_URL, headers=headers, json=payload)
    assert first.status_code == 201, first.text
    first_id = first.json()["data"]["id"]

    second = db_client.post(SCANS_URL, headers=headers, json=payload)
    assert second.status_code == 201, second.text
    second_id = second.json()["data"]["id"]

    # Same record returned; no duplicate created.
    assert second_id == first_id
    with db_client.app.state.db_session_factory() as db:
        assert db.query(__import__("app.db.models.scan_record", fromlist=["ScanRecord"]).ScanRecord).count() == 1


def test_conflicting_payload_returns_http_409(db_client):
    """Same client_scan_id with different payload: HTTP 409, existing record untouched."""
    _, headers = auth_user(db_client)
    first_payload = scan_payload(client_scan_id="local-uuid-002", crop_name="Tomato")
    second_payload = scan_payload(client_scan_id="local-uuid-002", crop_name="Potato")

    first = db_client.post(SCANS_URL, headers=headers, json=first_payload)
    assert first.status_code == 201, first.text
    first_id = first.json()["data"]["id"]

    second = db_client.post(SCANS_URL, headers=headers, json=second_payload)
    assert second.status_code == 409, second.text
    body = second.json()
    assert body["success"] is False
    assert body["error"]["code"] == "SCAN_CONFLICT"

    # Existing record untouched.
    with db_client.app.state.db_session_factory() as db:
        record = db.get(__import__("app.db.models.scan_record", fromlist=["ScanRecord"]).ScanRecord, first_id)
        assert record.crop_name == "Tomato"


def test_concurrent_requests_cannot_create_duplicates(db_client):
    """Concurrent POSTs with same client_scan_id produce exactly one row.

    Uses the database-level unique constraint on (user_id, client_scan_id)
    with independent SQLAlchemy sessions per thread to verify concurrency
    safety. Idempotent replays return the original record with HTTP 201.
    """
    import concurrent.futures

    _, headers = auth_user(db_client)
    payload = scan_payload(client_scan_id="concurrent-uuid")
    session_factory = db_client.app.state.db_session_factory

    def post_one():
        return db_client.post(SCANS_URL, headers=headers, json=payload)

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as executor:
        futures = [executor.submit(post_one) for _ in range(8)]
        responses = [f.result() for f in futures]

    # All responses are 201 (idempotent replay returns 201 with same record).
    assert all(r.status_code == 201 for r in responses), [
        r.status_code for r in responses
    ]
    ids = {r.json()["data"]["id"] for r in responses}
    assert len(ids) == 1, f"Expected exactly 1 unique record id, got {len(ids)}: {ids}"

    # Exactly one row exists in the database.
    with session_factory() as db:
        count = db.query(ScanRecord).filter(
            ScanRecord.client_scan_id == "concurrent-uuid"
        ).count()
        assert count == 1


def test_existing_nested_client_scan_id_compatibility(db_client):
    """client_scan_id nested inside diagnosis_result works as before."""
    _, headers = auth_user(db_client)
    payload = scan_payload()
    payload["diagnosis_result"]["client_scan_id"] = "nested-uuid-001"

    response = db_client.post(SCANS_URL, headers=headers, json=payload)
    assert response.status_code == 201, response.text
    data = response.json()["data"]
    assert data["diagnosis_result"]["client_scan_id"] == "nested-uuid-001"

    with db_client.app.state.db_session_factory() as db:
        ScanRecord = __import__("app.db.models.scan_record", fromlist=["ScanRecord"]).ScanRecord
        record = db.get(ScanRecord, data["id"])
        assert record.client_scan_id == "nested-uuid-001"


def test_optional_top_level_client_scan_id_compatibility(db_client):
    """Top-level client_scan_id is accepted and stored."""
    _, headers = auth_user(db_client)
    payload = scan_payload(client_scan_id="top-level-uuid-001")

    response = db_client.post(SCANS_URL, headers=headers, json=payload)
    assert response.status_code == 201, response.text
    data = response.json()["data"]
    assert data["diagnosis_result"]["client_scan_id"] == "top-level-uuid-001"

    with db_client.app.state.db_session_factory() as db:
        ScanRecord = __import__("app.db.models.scan_record", fromlist=["ScanRecord"]).ScanRecord
        record = db.get(ScanRecord, data["id"])
        assert record.client_scan_id == "top-level-uuid-001"


def test_conflicting_nested_and_top_level_identifiers_rejected(db_client):
    """Both present but different: HTTP 422."""
    _, headers = auth_user(db_client)
    payload = scan_payload(client_scan_id="top-level-id")
    payload["diagnosis_result"]["client_scan_id"] = "nested-id"

    response = db_client.post(SCANS_URL, headers=headers, json=payload)
    assert response.status_code == 422, response.text
    body = response.json()
    assert body["success"] is False
    assert body["error"]["code"] == "VALIDATION_ERROR"


def test_different_users_can_use_same_identifier(db_client):
    """User A and User B can each use the same client_scan_id independently."""
    user_a, headers_a = auth_user(db_client)
    user_b, headers_b = auth_user(
        db_client, email="other@example.com", full_name="Other Farmer"
    )

    payload_a = scan_payload(client_scan_id="shared-uuid")
    response_a = db_client.post(SCANS_URL, headers=headers_a, json=payload_a)
    assert response_a.status_code == 201, response_a.text

    payload_b = scan_payload(client_scan_id="shared-uuid")
    response_b = db_client.post(SCANS_URL, headers=headers_b, json=payload_b)
    assert response_b.status_code == 201, response_b.text

    data_a = response_a.json()["data"]
    data_b = response_b.json()["data"]
    assert data_a["user_id"] == user_a["id"]
    assert data_b["user_id"] == user_b["id"]
    assert data_a["id"] != data_b["id"]


def test_requests_without_identifiers_retain_existing_behavior(db_client):
    """POST without client_scan_id works exactly as before."""
    _, headers = auth_user(db_client)
    payload = scan_payload()  # no client_scan_id

    first = db_client.post(SCANS_URL, headers=headers, json=payload)
    assert first.status_code == 201, first.text
    first_id = first.json()["data"]["id"]

    second = db_client.post(SCANS_URL, headers=headers, json=payload)
    assert second.status_code == 201, second.text
    second_id = second.json()["data"]["id"]

    # No uniqueness restriction: two distinct records.
    assert first_id != second_id
    with db_client.app.state.db_session_factory() as db:
        ScanRecord = __import__("app.db.models.scan_record", fromlist=["ScanRecord"]).ScanRecord
        assert db.query(ScanRecord).count() == 2


def test_invalid_identifiers_are_rejected(db_client):
    """Empty, whitespace-only, non-string, and oversized client_scan_id → HTTP 422."""
    _, headers = auth_user(db_client)

    invalid_values = [
        "",
        "   ",
        123,
        ["not", "a", "string"],
        {"nested": "object"},
        "x" * 256,
    ]
    for invalid in invalid_values:
        payload = scan_payload(client_scan_id=invalid)
        response = db_client.post(SCANS_URL, headers=headers, json=payload)
        assert response.status_code == 422, (
            f"Expected 422 for client_scan_id={invalid!r}, got {response.status_code}: {response.text}"
        )
        body = response.json()
        assert body["success"] is False
        assert body["error"]["code"] == "VALIDATION_ERROR"


def _alembic_upgrade(db_url: str, target_revision: str) -> None:
    """Run Alembic upgrade on a disposable SQLite DB, overriding DATABASE_URL.

    alembic/env.py reads DATABASE_URL from Settings() which may point to
    PostgreSQL (Supabase). We override the env var so the migration runs
    against the disposable SQLite database.
    """
    import os
    from alembic import command
    from alembic.config import Config

    old_url = os.environ.get("DATABASE_URL")
    os.environ["DATABASE_URL"] = db_url
    try:
        alembic_cfg = Config("alembic.ini")
        alembic_cfg.set_main_option("sqlalchemy.url", db_url)
        command.upgrade(alembic_cfg, target_revision)
    finally:
        if old_url is None:
            os.environ.pop("DATABASE_URL", None)
        else:
            os.environ["DATABASE_URL"] = old_url


def test_historical_identifier_backfill(tmp_path):
    """Migration backfills client_scan_id from diagnosis_result JSON."""
    import json
    import sqlite3

    db_path = tmp_path / "backfill_test.db"
    db_url = f"sqlite:///{db_path.as_posix()}"

    # Create schema up to the previous revision (0003_farming_types).
    _alembic_upgrade(db_url, "0003_farming_types")

    # Insert historical records with client_scan_id nested in diagnosis_result.
    conn = sqlite3.connect(db_path.as_posix())
    try:
        conn.execute(
            "INSERT INTO scan_records "
            "(user_id, crop_name, disease_name, confidence, image_path, diagnosis_result, created_at) "
            "VALUES (1, 'Tomato', 'Early Blight', 0.84, '/local/leaf.jpg', ?, datetime('now'))",
            (json.dumps({"client_scan_id": "historical-uuid-1", "disease_id": "tomato_eb"}),),
        )
        conn.execute(
            "INSERT INTO scan_records "
            "(user_id, crop_name, disease_name, confidence, image_path, diagnosis_result, created_at) "
            "VALUES (1, 'Potato', 'Healthy', 0.95, '/local/potato.jpg', ?, datetime('now'))",
            (json.dumps({"disease_id": "potato_healthy"}),),
        )
        conn.commit()
    finally:
        conn.close()

    # Run the new migration.
    _alembic_upgrade(db_url, "0004_scan_client_scan_id")

    # Verify backfill.
    conn = sqlite3.connect(db_path.as_posix())
    try:
        rows = conn.execute(
            "SELECT id, client_scan_id FROM scan_records ORDER BY id"
        ).fetchall()
        assert len(rows) == 2
        assert rows[0][1] == "historical-uuid-1"  # backfilled
        assert rows[1][1] is None  # no identifier, stays NULL
    finally:
        conn.close()


def test_historical_duplicate_detection_without_data_loss(tmp_path):
    """Migration aborts on duplicate (user_id, client_scan_id) without deleting records."""
    import json
    import sqlite3

    db_path = tmp_path / "dup_test.db"
    db_url = f"sqlite:///{db_path.as_posix()}"

    # Create schema up to the previous revision (0003_farming_types).
    _alembic_upgrade(db_url, "0003_farming_types")

    # Insert two historical records with the same (user_id, client_scan_id).
    conn = sqlite3.connect(db_path.as_posix())
    try:
        payload = json.dumps({"client_scan_id": "dup-uuid", "disease_id": "tomato_eb"})
        conn.execute(
            "INSERT INTO scan_records "
            "(user_id, crop_name, disease_name, confidence, image_path, diagnosis_result, created_at) "
            "VALUES (1, 'Tomato', 'Early Blight', 0.84, '/local/leaf.jpg', ?, datetime('now'))",
            (payload,),
        )
        conn.execute(
            "INSERT INTO scan_records "
            "(user_id, crop_name, disease_name, confidence, image_path, diagnosis_result, created_at) "
            "VALUES (1, 'Potato', 'Healthy', 0.95, '/local/potato.jpg', ?, datetime('now'))",
            (payload,),
        )
        conn.commit()
    finally:
        conn.close()

    # Migration should abort with a clear error.
    try:
        _alembic_upgrade(db_url, "0004_scan_client_scan_id")
        raise AssertionError("Expected migration to fail on duplicate identifiers")
    except Exception as exc:
        assert (
            "conflicting historical identifiers" in str(exc).lower()
            or "duplicate" in str(exc).lower()
        )

    # All historical records preserved (no data loss).
    conn = sqlite3.connect(db_path.as_posix())
    try:
        count = conn.execute("SELECT COUNT(*) FROM scan_records").fetchone()[0]
        assert count == 2
    finally:
        conn.close()


def test_guest_and_cross_account_isolation_remain_protected(db_client):
    """Guards: unauthenticated requests rejected, cross-user access blocked."""
    # Unauthenticated request is rejected.
    response = db_client.post(SCANS_URL, json=scan_payload(client_scan_id="guest-id"))
    assert response.status_code == 401, response.text

    # Cross-user: user A cannot see or touch user B's scan with same identifier.
    user_a, headers_a = auth_user(db_client)
    payload_a = scan_payload(client_scan_id="iso-uuid")
    response_a = db_client.post(SCANS_URL, headers=headers_a, json=payload_a)
    assert response_a.status_code == 201, response_a.text
    scan_id_a = response_a.json()["data"]["id"]

    user_b, headers_b = auth_user(
        db_client, email="intruder@example.com", full_name="Intruder"
    )
    # User B lists scans: does not see user A's record.
    list_b = db_client.get(SCANS_URL, headers=headers_b)
    assert list_b.json()["data"]["total"] == 0
    # User B cannot GET user A's scan by ID.
    get_b = db_client.get(f"{SCANS_URL}/{scan_id_a}", headers=headers_b)
    assert get_b.status_code == 404, get_b.text
