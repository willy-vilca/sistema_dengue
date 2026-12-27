from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from uuid import uuid4
from zoneinfo import ZoneInfo

from test_phase1 import login
from test_phase2 import payload, send
from test_phase2 import world as territory_world
from test_phase4 import assign

world = territory_world


def command(**kwargs):
    return {"request_id": str(uuid4()), **kwargs}


def grant(client, admin, account, access, verify=False):
    u = send(client, "GET", "/auth/me", account)
    body = {k: u[k] for k in ("name", "email", "phone", "role", "active")}
    body.update(case_access=access, case_verify=verify, reason="Permiso sintético QA")
    return send(client, "PATCH", "/admin/users/" + u["id"], admin, body)


def report_body(home, quantity):
    return command(
        property_id=home["id"],
        diagnosis_date=datetime.now(ZoneInfo("America/Lima")).date().isoformat(),
        quantity=quantity,
        diagnosis_declared=True,
        privacy_ack=True,
        source="household",
        note="Registro sintético",
    )


def change(client, token, r, status=200, **kwargs):
    return send(
        client,
        "POST",
        f"/cases/{r['id']}/change",
        token,
        command(version=r["version"], reason="Revisión sintética", **kwargs),
        status,
    )


def test_cases_workflow_privacy_and_counts(client, world):
    admin, owner, worker, outsider = [world[k] for k in ("admin", "owner", "worker", "outsider")]
    h = send(client, "POST", "/properties", owner, payload(world, "Caso QA"), 201)
    other = send(
        client,
        "POST",
        "/properties",
        admin,
        payload(world, "Otra zona", lng=-75.668, sector=1),
        201,
    )
    body = report_body(h, 1)
    send(client, "POST", "/cases", owner, {**body, "diagnosis_declared": False}, 422)
    send(client, "POST", "/cases", owner, {**body, "privacy_ack": False}, 422)
    send(client, "POST", "/cases", owner, {**body, "quantity": 0}, 422)
    send(client, "POST", "/cases", owner, {**body, "quantity": True}, 422)
    send(client, "POST", "/cases", owner, {**body, "patient_dni": "QA"}, 422)
    send(client, "POST", "/cases", owner, {**body, "source": "authorized_record"}, 403)
    send(client, "POST", "/cases", worker, body, 403)
    send(client, "GET", "/cases", worker, status=403)
    send(client, "GET", "/cases", admin, status=403)
    send(client, "GET", "/cases/summary", worker, status=403)
    r = send(client, "POST", "/cases", owner, body, 201)
    assert send(client, "POST", "/cases", owner, body, 201)["id"] == r["id"]
    send(client, "POST", "/cases", owner, {**body, "quantity": 2}, 409)
    b = report_body(h, 3)
    send(client, "POST", "/cases", owner, b, 409)
    many = send(client, "POST", "/cases", owner, {**b, "duplicate_ack": True}, 201)
    for path in (f"/cases/{r['id']}", f"/cases/{r['id']}/history", f"/cases?property_id={h['id']}"):
        send(client, "GET", path, outsider, status=404)
    change(
        client, owner, r, 403, action="verify", verified=1, verification_source="authorized_record"
    )
    comm = send(client, "GET", "/territory/map?layer=cases", owner)
    assert comm["markers"] == [] and comm["sectors"][0]["suppressed"]
    assert set(comm["sectors"][0]) == {"id", "name", "boundary", "suppressed"}
    send(client, "GET", "/cases/summary?date_from=2020-01-01", owner, status=403)
    send(client, "GET", "/cases/export", owner, status=403)
    grant(client, admin, worker, True)
    worker = login(client, "territory-worker@example.com", "Synthetic-Password-123!x")
    send(client, "POST", "/cases", worker, report_body(other, 2), 404)
    reviewed = change(client, worker, many, action="review")
    change(
        client,
        worker,
        reviewed,
        403,
        action="verify",
        verified=1,
        verification_source="authorized_record",
    )
    grant(client, admin, admin, True, True)
    admin = login(client, "admin@example.com")
    change(
        client,
        admin,
        reviewed,
        422,
        action="verify",
        verified=4,
        verification_source="authorized_record",
    )
    partial = change(
        client,
        admin,
        reviewed,
        action="verify",
        verified=1,
        verification_source="authorized_record",
    )
    assert partial["status"] == "partial"
    change(client, worker, partial, 403, action="correct", quantity=2)
    corrected = change(client, admin, partial, action="correct", quantity=2)
    assert corrected["verified"] == 0 and corrected["quantity"] == 2
    verified = change(
        client,
        admin,
        corrected,
        action="verify",
        verified=2,
        verification_source="authorized_record",
    )
    assert verified["status"] == "verified"
    discarded = change(client, admin, r, action="discard")
    assert discarded["status"] == "discarded"
    visit = assign(client, {**world, "admin": admin}, h)
    workers = send(client, "GET", "/cases/workers?property_id=" + h["id"], admin)
    assigned = change(
        client,
        admin,
        verified,
        action="followup",
        assigned_to=workers[0]["id"],
        due_date=datetime.now(ZoneInfo("America/Lima")).date().isoformat(),
        inspection_id=visit["id"],
    )
    assert assigned["inspection_id"] == visit["id"]
    closed = change(client, admin, assigned, action="close")
    assert closed["closed"] and closed["verified"] == 2
    summary = send(client, "GET", "/cases/summary", admin)["sectors"][0]
    assert (summary["homes"], summary["reported"], summary["verified"], summary["pending"]) == (
        1,
        2,
        2,
        0,
    )
    history = send(client, "GET", f"/cases/{many['id']}/history", owner)
    assert len(history) == 7 and history[0]["kind"] == "close"
    assert history[-1]["kind"] == "created"
    assert h["id"] not in str(
        send(client, "GET", "/admin/audit?action=case.aggregate_export", admin)
    )
    # Above threshold: distinct households rather than number of reports.
    for i in range(1, 5):
        home = send(
            client,
            "POST",
            "/properties",
            admin,
            payload(world, f"Grupo {i}", lat=-13.998 + i * 0.001, lng=-75.698),
            201,
        )
        send(client, "POST", "/cases", admin, report_body(home, i + 1), 201)
    safe = send(client, "GET", "/territory/map?layer=cases", owner)
    assert safe["markers"] == [] and safe["sectors"][0]["reported_band"] == "15–19"
    assert set(safe["sectors"][0]) == {"id", "name", "boundary", "suppressed", "reported_band"}
    assert h["id"] not in str(safe)
    precise = send(client, "GET", "/territory/map?layer=cases", worker)
    assert len(precise["markers"]) == 5 and any(m["id"] == h["id"] for m in precise["markers"])
    csv = send(client, "GET", "/cases/export", admin)["csv"]
    assert h["code"] not in csv and "Verificados" in csv
    grant(client, admin, worker, False)
    send(client, "GET", "/cases", worker, status=401)
    worker = login(client, "territory-worker@example.com", "Synthetic-Password-123!x")
    send(client, "GET", f"/cases/{many['id']}", worker, status=403)
    world["admin"] = admin


def test_concurrent_replay_and_stale_version(client, world):
    admin = world["admin"]
    home = send(
        client,
        "POST",
        "/properties",
        admin,
        payload(world, "Concurrente", lat=-13.992, lng=-75.695),
        201,
    )
    body = report_body(home, 2)

    def post():
        return send(client, "POST", "/cases", admin, body, 201)

    with ThreadPoolExecutor(max_workers=2) as pool:
        a, b = list(pool.map(lambda _: post(), range(2)))
    assert a["id"] == b["id"]
    change(client, admin, a, action="review")
    change(client, admin, a, 409, action="correct", quantity=1)


def test_case_safety_invalid_permission_and_filters(client, world):
    admin = world["admin"]
    worker = login(client, "territory-worker@example.com", "Synthetic-Password-123!x")
    user = send(client, "GET", "/auth/me", worker)
    body = {k: user[k] for k in ("name", "email", "phone", "role", "active")}
    body.update(case_access=False, case_verify=True, reason="Permiso inválido de QA")
    send(client, "PATCH", "/admin/users/" + user["id"], admin, body, 422)
    # Unauthorized worker cannot receive even the case overlay or export.
    for path in ("/territory/map?layer=cases", "/cases/export", "/cases/summary"):
        send(client, "GET", path, worker, status=403)
    home = send(
        client,
        "POST",
        "/properties",
        admin,
        payload(world, "Fecha futura", lat=-13.993, lng=-75.693),
        201,
    )
    data = report_body(home, 1)
    send(client, "POST", "/cases", admin, {**data, "diagnosis_date": "2099-01-01"}, 422)
    send(client, "GET", "/cases/summary?date_from=2099-01-01", admin, status=422)
    assert client.get("/api/v1/cases").status_code == 401
    # Common property detail and map must not expose case metadata even to admin.
    detail = send(client, "GET", "/properties/" + home["id"], admin)
    assert not any("case" in key for key in detail)
    ordinary_map = send(client, "GET", "/territory/map?layer=properties", admin)
    assert all("reported" not in marker for marker in ordinary_map["markers"])
