import base64
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from io import BytesIO
from uuid import uuid4

from PIL import Image
from test_phase1 import create_worker
from test_phase2 import send
from test_phase2 import world as territory_world
from test_phase3 import point_body, setup_home

from app.models import utcnow

world = territory_world


def command(version=None, **kwargs):
    value = {"request_id": str(uuid4()), **kwargs}
    if version is not None:
        value["version"] = version
    return value


def date_in(days=2):
    return (utcnow().date() + timedelta(days=days)).isoformat()


def photo():
    buf = BytesIO()
    Image.new("RGB", (24, 24), "green").save(buf, format="PNG")
    return {"content_type": "image/png", "base64_data": base64.b64encode(buf.getvalue()).decode()}


def assign(client, world, home, worker_id=None):
    workers = send(client, "GET", "/inspections/workers?property_id=" + home["id"], world["admin"])
    if worker_id is None:
        worker_id = workers[0]["id"]
    payload = command(
        property_id=home["id"], worker_id=worker_id, schedule_date=date_in(), note="Agenda QA"
    )
    visit = send(client, "POST", "/inspections", world["admin"], payload, 201)
    assert send(client, "POST", "/inspections", world["admin"], payload, 201)["id"] == visit["id"]
    return visit


def test_visit_workflow_verification_and_followup(client, world):
    home, types = setup_home(client, world, "Inspección QA", -13.998, -75.698)
    admin, worker, owner = [world[k] for k in ("admin", "worker", "owner")]
    root = "/properties/" + home["id"]
    a = send(client, "POST", root + "/points", owner, point_body(home, types), 201)
    b = send(
        client,
        "POST",
        root + "/points",
        owner,
        point_body(home, types, name="Maceta QA", space=1, status="protected"),
        201,
    )
    visit = assign(client, world, home)
    path = "/inspections/" + visit["id"]
    assert send(client, "GET", "/inspections?search=" + home["code"], admin)[0]["id"] == visit["id"]
    assert send(client, "GET", "/inspections?search=NO-EXISTE-QA", admin) == []
    assert send(client, "GET", "/inspections?date_from=" + date_in(3), owner) == []
    assert send(client, "GET", "/inspections?date_from=" + date_in(), owner)[0]["id"] == visit["id"]
    assert send(client, "GET", path, owner)["status"] == "scheduled"
    assert any(
        "Visita" in m
        for x in send(client, "GET", "/prevention/alerts", owner)
        for m in x["messages"]
    )
    send(client, "POST", path + "/start", owner, command(visit["version"]), 403)
    send(client, "POST", path + "/start", admin, command(visit["version"]), 403)
    visit = send(client, "POST", path + "/start", worker, command(visit["version"]))
    spaces = [s["id"] for s in home["spaces"]]
    send(
        client,
        "POST",
        path + "/finish",
        worker,
        command(visit["version"], status="completed", space_ids=spaces),
        422,
    )
    # Verify one version without modifying the inventory; correct the other atomically.
    v = command(
        visit["version"],
        point_id=b["id"],
        point_version=b["version"],
        note="Coincide",
        photo=photo(),
    )
    visit = send(client, "POST", path + "/observations", worker, v)
    assert send(client, "POST", path + "/observations", worker, v)["version"] == visit["version"]
    corrected = {
        **point_body(home, types, status="protected"),
        "version": a["version"],
        "action_note": "Tapa instalada",
    }
    v = command(visit["version"], point_id=a["id"], point_version=a["version"], point=corrected)
    visit = send(client, "POST", path + "/observations", worker, v)
    assert send(client, "POST", path + "/observations", worker, v)["version"] == visit["version"]
    new = point_body(home, types, status="risk", name="Depósito descubierto", space=1)
    visit = send(
        client, "POST", path + "/observations", worker, command(visit["version"], point=new)
    )
    points = send(client, "GET", root + "/points", owner)
    assert len(points) == 3 and sum(p["status"] == "protected" for p in points) == 2
    assert all(p["verification"] == "not_verified" for p in points)
    task = send(
        client,
        "POST",
        path + "/followups",
        worker,
        command(
            visit["version"],
            point_id=a["id"],
            finding="Tapa floja",
            recommendation="Ajustar la tapa",
            responsibility="household",
            due_date=date_in(),
        ),
        201,
    )
    visit = send(client, "GET", path, worker)
    send(
        client,
        "POST",
        path + "/finish",
        worker,
        command(visit["version"], status="closed", note="Cerrada"),
        409,
    )
    visit = send(
        client,
        "POST",
        path + "/finish",
        worker,
        command(visit["version"], status="completed", space_ids=spaces, photo=photo()),
    )
    assert visit["status"] == "completed" and visit["finished_by"]
    for h in (admin, worker, owner):
        detail = send(client, "GET", path, h)
        assert len(detail["results"]) == 3 and detail["status"] == "completed"
        items = send(client, "GET", root + "/points", h)
        assert all(p["verification"] == "verified" for p in items)
        fixed = next(p for p in items if p["id"] == a["id"])
        assert fixed["last_verification"]["declared"]["status"] == "risk"
        assert fixed["last_verification"]["observed"]["status"] == "protected"
    assert send(client, "GET", "/inspections/panel", worker)["visits"]["completed"] == 1
    history = send(client, "GET", path + "/history", owner)
    img = next(e for e in history if e["has_photo"])
    assert (
        send(client, "GET", "/inspection-evidence/" + img["id"], owner)["content_type"]
        == "image/jpeg"
    )
    send(client, "GET", "/inspection-evidence/" + img["id"], world["neighbor"], status=404)
    send(client, "GET", path, world["neighbor"], status=404)
    taskpath = "/followups/" + task["id"]
    # Citizen changes a verified point; previous evidence stays but is stale.
    old = next(p for p in points if p["id"] == a["id"])
    edit = {
        **point_body(home, types, status="risk"),
        "version": old["version"],
        "action_note": "Cambio ciudadano",
    }
    changed = send(client, "PUT", root + "/points/" + a["id"], owner, edit)
    assert (
        changed["verification"] == "pending_reverification"
        and changed["last_verification"]["version"] == old["version"]
    )
    assert len(send(client, "GET", root + "/points/" + a["id"] + "/history", owner)) == 3
    send(
        client,
        "POST",
        taskpath + "/transition",
        owner,
        command(task["version"], status="verified", note="No permitido"),
        403,
    )
    task = send(
        client,
        "POST",
        taskpath + "/transition",
        owner,
        command(task["version"], status="done", note="Acción realizada", photo=photo()),
    )
    task = send(
        client,
        "POST",
        taskpath + "/transition",
        worker,
        command(task["version"], status="reopened", note="Revisar otra vez", next_date=date_in(3)),
    )
    assert task["followup_visit_id"] and task["status"] == "reopened"
    task = send(
        client,
        "POST",
        taskpath + "/transition",
        owner,
        command(task["version"], status="done", note="Corrección adicional"),
    )
    task = send(
        client,
        "POST",
        taskpath + "/transition",
        worker,
        command(task["version"], status="verified", note="Corrección comprobada"),
    )
    assert task["status"] == "verified"
    trail = send(client, "GET", taskpath + "/history", owner)
    assert [e["kind"] for e in trail] == [
        "task_verified",
        "task_done",
        "task_reopened",
        "task_done",
        "task_created",
    ]
    assert all(e["actor"] and e["occurred_at_local"] for e in trail)
    assert (
        send(client, "GET", "/inspections/" + task["followup_visit_id"], owner)["parent_id"]
        == visit["id"]
    )


def test_closed_partial_reassignment_and_territorial_privacy(client, world):
    home, types = setup_home(client, world, "Cerrada QA", -13.996, -75.696)
    admin, worker, owner = [world[k] for k in ("admin", "worker", "owner")]
    other, other_auth = create_worker(client, admin, "inspection-worker2@example.com")
    send(
        client,
        "PUT",
        "/admin/users/" + other["id"] + "/sectors",
        admin,
        {"sector_ids": [world["sectors"][0]["id"]]},
    )
    original = send(client, "GET", "/inspections/workers?property_id=" + home["id"], admin)
    original_id = next(w["id"] for w in original if w["id"] != other["id"])
    visit = assign(client, world, home, original_id)
    path = "/inspections/" + visit["id"]
    send(client, "GET", path, other_auth, status=404)
    send(client, "POST", path + "/start", other_auth, command(visit["version"]), 404)
    visit = send(
        client,
        "PUT",
        path + "/assignment",
        admin,
        command(
            visit["version"], worker_id=other["id"], schedule_date=date_in(), note="Reasignación QA"
        ),
    )
    send(client, "GET", path, worker, status=404)
    assert send(client, "GET", path, other_auth)["worker_id"] == other["id"]
    assert not any(
        m["id"] == home["id"]
        for m in send(client, "GET", "/territory/map?layer=inspections", worker)["markers"]
    )
    assert any(
        m["id"] == home["id"]
        for m in send(client, "GET", "/territory/map?layer=inspections", other_auth)["markers"]
    )
    send(client, "GET", "/territory/map?layer=inspections", owner, status=403)
    point = send(
        client, "POST", "/properties/" + home["id"] + "/points", owner, point_body(home, types), 201
    )
    visit = send(client, "POST", path + "/start", other_auth, command(visit["version"]))
    body = command(visit["version"], status="closed", note="Vivienda cerrada", next_date=date_in(4))
    visit = send(client, "POST", path + "/finish", other_auth, body)
    assert send(client, "POST", path + "/finish", other_auth, body)["id"] == visit["id"]
    assert send(client, "GET", "/inspections/panel", other_auth)["visits"]["completed"] == 0
    after = send(client, "GET", "/properties/" + home["id"] + "/points", owner)[0]
    assert (
        after["id"] == point["id"]
        and after["status"] == "risk"
        and after["verification"] == "not_verified"
    )
    all_visits = send(client, "GET", "/inspections?property_id=" + home["id"], owner)
    assert len(all_visits) == 2
    child = next(v for v in all_visits if v["parent_id"] == visit["id"])
    childpath = "/inspections/" + child["id"]
    child = send(client, "POST", childpath + "/start", other_auth, command(child["version"]))
    send(
        client,
        "POST",
        childpath + "/finish",
        other_auth,
        command(child["version"], status="partial", note="Falta patio"),
        422,
    )
    child = send(
        client,
        "POST",
        childpath + "/finish",
        other_auth,
        command(child["version"], status="partial", note="Falta patio", next_date=date_in(5)),
    )
    assert child["status"] == "partial"
    outside, _ = setup_home(client, world, "Fuera QA", -13.995, -75.665, owner="outsider", sector=1)
    send(
        client,
        "POST",
        "/inspections",
        admin,
        command(property_id=outside["id"], worker_id=other["id"], schedule_date=date_in()),
        422,
    )
    assert send(client, "GET", "/inspections?worker_id=" + other["id"], admin)


def test_inspection_retry_concurrent_and_rollback(client, world):
    home, types = setup_home(client, world, "Concurrencia QA", -13.994, -75.694)
    admin, worker, owner = [world[k] for k in ("admin", "worker", "owner")]
    available = send(client, "GET", "/inspections/workers?property_id=" + home["id"], admin)
    # Select the original worker using the authenticated account.
    me = send(client, "GET", "/auth/me", worker)
    worker_id = me["id"] if "id" in me else me["user"]["id"]
    assert any(w["id"] == worker_id for w in available)
    body = command(property_id=home["id"], worker_id=worker_id, schedule_date=date_in())
    with ThreadPoolExecutor(2) as ex:
        results = list(
            ex.map(lambda _: send(client, "POST", "/inspections", admin, body, 201), range(2))
        )
    assert results[0]["id"] == results[1]["id"]
    visit = results[0]
    path = "/inspections/" + visit["id"]
    root = "/properties/" + home["id"]
    visit = send(client, "POST", path + "/start", worker, command(visit["version"]))
    # Failure after creating a point must roll back both entities.
    bad = command(
        visit["version"],
        point=point_body(home, types),
        photo={"content_type": "image/png", "base64_data": "invalid"},
    )
    send(client, "POST", path + "/observations", worker, bad, 422)
    assert send(client, "GET", root + "/points", owner) == []
    assert send(client, "GET", path, worker)["results"] == []
    good = command(visit["version"], point=point_body(home, types), photo=photo())
    with ThreadPoolExecutor(2) as ex:
        results = list(
            ex.map(lambda _: send(client, "POST", path + "/observations", worker, good), range(2))
        )
    assert results[0]["version"] == results[1]["version"]
    assert len(send(client, "GET", root + "/points", owner)) == 1
    assert len(send(client, "GET", path, worker)["results"]) == 1
    send(client, "POST", path + "/observations", worker, {**good, "note": "Otro cuerpo"}, 409)
