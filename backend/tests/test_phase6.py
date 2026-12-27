"""TP-08: independent rounds, fixed roster, assignments, attempts and privacy."""

from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

from test_phase1 import create_worker
from test_phase2 import payload, polygon, send
from test_phase2 import world as territory_world
from test_phase3 import point_body, setup_home
from test_phase5 import command, report_body

world = territory_world


def test_campaign_rounds_and_privacy(client, world):
    admin, owner, worker, outsider = (world[k] for k in ("admin", "owner", "worker", "outsider"))
    second, worker2 = create_worker(client, admin, "campaign-worker@example.com")
    a, b = (s["id"] for s in world["sectors"])
    send(client, "PUT", f"/admin/users/{second['id']}/sectors", admin, {"sector_ids": [a, b]})
    first = send(client, "GET", "/auth/me", worker)
    home, types = setup_home(client, world, "F6 A", -13.998, -75.698)
    home2 = send(
        client, "POST", "/properties", admin, payload(world, "F6 B", lng=-75.668, sector=1), 201
    )
    home3 = send(
        client, "POST", "/properties", admin, payload(world, "F6 C", lat=-13.994, lng=-75.694), 201
    )
    send(
        client,
        "POST",
        "/properties",
        outsider,
        payload(world, "F6 D", lat=-13.992, lng=-75.692),
        201,
    )
    root = f"/properties/{home['id']}"
    send(client, "POST", root + "/points", owner, point_body(home, types), 201)
    preventive = send(client, "GET", root + "/prevention", owner)
    report = send(client, "POST", "/cases", owner, report_body(home, 2), 201)
    date = datetime.now(ZoneInfo("America/Lima")).date()
    today = date.isoformat()
    tomorrow = (date + timedelta(days=1)).isoformat()
    end = (date + timedelta(days=4)).isoformat()
    body = command(
        name="Campaña QA",
        reason="Planificación sintética",
        description="Privado",
        notes="No publicar",
        announcement="Jornada comunitaria de demostración",
        start_date=today,
        end_date=end,
        sector_ids=[a, b],
        rounds=[
            {"name": "Primera", "schedule_date": today},
            {"name": "Segunda", "schedule_date": tomorrow},
        ],
    )
    send(client, "POST", "/campaigns", owner, body, 403)
    send(client, "POST", "/campaigns", admin, {**body, "end_date": today}, 422)
    c = send(client, "POST", "/campaigns", admin, body, 201)
    assert send(client, "POST", "/campaigns", admin, body, 201)["id"] == c["id"]
    path = "/campaigns/" + c["id"]
    assert send(client, "GET", "/campaigns", owner) == []
    assert send(client, "GET", "/campaigns", worker) == []

    def change(action, expected=200, **fields):
        nonlocal c
        result = send(
            client,
            "POST",
            path + "/" + action,
            admin,
            command(version=c["version"], **fields),
            expected,
        )
        if expected == 200:
            c = result
        return result

    send(
        client,
        "POST",
        path + "/transition",
        admin,
        command(version=c["version"], status="scheduled"),
        422,
    )
    change("targets", mode="sector", sector_ids=[b], reason="Sector B")
    change("targets", mode="individual", property_ids=[home["id"]], reason="Vivienda A")
    change(
        "targets",
        mode="perimeter",
        boundary=polygon(-75.695, -13.995, 0.002),
        reason="Perímetro sintético",
    )
    assert c["progress"]["total"] == 6
    new = send(
        client,
        "POST",
        "/properties",
        admin,
        payload(world, "F6 nueva", lat=-13.996, lng=-75.666, sector=1),
        201,
    )
    assert send(client, "GET", path, admin)["progress"]["total"] == 6
    # Remove and explicitly restore a target, no duplication.
    change("targets", mode="remove", property_ids=[home3["id"]], reason="Ajuste")
    assert c["coverage"]["total"] == 2
    change("targets", mode="individual", property_ids=[home3["id"]], reason="Restaurar")
    change("assignments", 422, scope="campaign", worker_ids=[first["id"]], reason="Fuera de zona")
    change("assignments", scope="campaign", worker_ids=[second["id"]], reason="Base")
    change(
        "assignments",
        scope="sector",
        sector_id=a,
        worker_ids=[first["id"], second["id"]],
        reason="Brigada",
    )
    r1, r2 = (r["id"] for r in c["rounds"])
    change("assignments", scope="round", round_id=r2, worker_ids=[second["id"]], reason="Ronda dos")
    change(
        "assignments",
        scope="property",
        round_id=r1,
        property_id=home3["id"],
        worker_ids=[first["id"]],
        reason="Asignación individual",
    )
    change("transition", status="scheduled")
    assert len(send(client, "GET", "/campaigns", owner)) == 1
    own = send(client, "GET", path, owner)
    assert "reason" not in own and "progress" not in own and "notes" not in own
    own_tasks = send(client, "GET", path + "/tasks", owner)
    assert len(own_tasks) == 2 and all(t["code"] == home["code"] for t in own_tasks)
    assert all("latitude" not in t and "assignees" not in t for t in own_tasks)
    assert send(client, "GET", path + "/tasks", outsider) == []
    send(client, "GET", path + "/map?round_id=" + r1, owner, status=403)
    tasks = send(client, "GET", path + "/tasks?round_id=" + r1, admin)
    by = {t["property_id"]: t for t in tasks}
    task = by[home["id"]]
    other = by[home2["id"]]
    single = by[home3["id"]]
    taskpath = "/campaign-tasks/" + task["id"]
    otherpath = "/campaign-tasks/" + other["id"]
    send(client, "GET", otherpath, worker, status=404)
    send(client, "GET", "/campaign-tasks/" + single["id"], worker2, status=404)
    send(
        client,
        "POST",
        taskpath + "/result",
        owner,
        command(version=task["version"], status="performed"),
        403,
    )
    send(
        client,
        "POST",
        taskpath + "/result",
        worker,
        command(version=task["version"], status="performed"),
        409,
    )
    change("transition", status="in_progress")
    req = command(version=task["version"], status="performed")
    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(
            pool.map(
                lambda h: client.post(
                    "/api/v1" + taskpath + "/result",
                    headers=h,
                    json={**req, "request_id": command()["request_id"]},
                ),
                [worker, worker2],
            )
        )
    assert sorted(r.status_code for r in results) == [200, 409]
    done = send(client, "GET", taskpath, worker)
    assert done["status"] == "performed" and done["executor"]
    send(
        client,
        "POST",
        taskpath + "/result",
        worker,
        command(version=done["version"], status="performed"),
        409,
    )
    closed = send(
        client,
        "POST",
        otherpath + "/result",
        worker2,
        command(
            version=other["version"], status="closed", note="Puerta cerrada QA", next_date=today
        ),
    )
    reschedule = command(
        version=closed["version"], status="rescheduled", note="Nueva fecha QA", next_date=tomorrow
    )
    scheduled = send(client, "POST", otherpath + "/result", worker2, reschedule)
    assert (
        send(client, "POST", otherpath + "/result", worker2, reschedule)["version"]
        == scheduled["version"]
    )
    send(client, "POST", otherpath + "/result", worker2, {**reschedule, "note": "Modificado"}, 409)
    send(
        client,
        "POST",
        otherpath + "/result",
        worker2,
        command(version=scheduled["version"], status="performed"),
        422,
    )
    c = send(client, "GET", path, admin)
    assert c["progress"] == {"total": 6, "performed": 1, "pending": 5, "percent": 16.7}
    assert c["coverage"]["complete"] == 0
    assert [r["progress"]["performed"] for r in c["rounds"]] == [1, 0]
    for round_id, expected in ((r1, 1), (r2, 0)):
        m = send(client, "GET", path + "/map?round_id=" + round_id, admin)
        assert sum(x["campaign_status"] == "performed" for x in m["markers"]) == expected
        assert any(
            x["code"] == new["code"] and x["campaign_status"] == "outside" for x in m["markers"]
        )
    send(client, "GET", taskpath + "/history", owner, status=403)
    history = send(client, "GET", otherpath + "/history", worker2)
    assert [e["after"]["status"] for e in history] == ["rescheduled", "closed"]
    corrected = send(
        client,
        "POST",
        taskpath + "/correct",
        admin,
        command(version=done["version"], reason="Rectificación QA"),
    )
    assert corrected["status"] == "pending"
    final = send(
        client,
        "POST",
        taskpath + "/result",
        worker,
        command(version=corrected["version"], status="performed"),
    )
    assert final["executor"] == first["name"]
    assert len(send(client, "GET", taskpath + "/history", admin)) == 3
    c = send(client, "GET", path, admin)
    send(
        client,
        "POST",
        path + "/transition",
        admin,
        command(version=c["version"], status="completed"),
        422,
    )
    change(
        "transition",
        status="completed",
        acknowledge_pending=True,
        reason="Cierre con pendientes QA",
    )
    assert c["status"] == "completed" and c["progress"]["pending"] == 5
    send(
        client,
        "POST",
        otherpath + "/result",
        worker2,
        command(version=scheduled["version"], status="performed"),
        409,
    )
    assert send(client, "GET", root + "/prevention", owner) == preventive
    assert send(client, "GET", "/cases/" + report["id"], owner) == report
    assert any(
        e["kind"] == "transition" and e["after"].get("unfinished_tasks") == 5
        for e in send(client, "GET", path + "/history", admin)
    )


def test_draft_edit_cancellation_and_restricted_evidence(client, world):
    import base64
    from io import BytesIO

    from PIL import Image

    admin, owner, worker, outsider = (world[k] for k in ("admin", "owner", "worker", "outsider"))
    sector = world["sectors"][0]["id"]
    worker_id = send(client, "GET", "/auth/me", worker)["id"]
    home = send(
        client,
        "POST",
        "/properties",
        owner,
        payload(world, "F6 evidencia", lat=-13.999, lng=-75.699),
        201,
    )
    date = datetime.now(ZoneInfo("America/Lima")).date()
    body = command(
        name="Borrador QA",
        reason="Motivo original",
        start_date=date.isoformat(),
        end_date=date.isoformat(),
        sector_ids=[sector],
        rounds=[{"name": "Ronda QA", "schedule_date": date.isoformat()}],
    )
    c = send(client, "POST", "/campaigns", admin, body, 201)
    path = "/campaigns/" + c["id"]
    body = {
        **body,
        **command(version=c["version"], name="Campaña editada", reason="Motivo corregido"),
    }
    c = send(client, "PUT", path, admin, body)
    assert c["reason"] == "Motivo corregido"
    event = send(client, "GET", path + "/history", admin)[0]
    assert (
        event["before"]["reason"] == "Motivo original"
        and event["after"]["reason"] == "Motivo corregido"
    )
    candidates = send(client, "GET", path + "/candidates", admin)
    assert home["code"] in {h["code"] for h in candidates["markers"]}
    send(client, "GET", path + "/candidates", worker, status=403)
    c = send(
        client,
        "POST",
        path + "/targets",
        admin,
        command(
            version=c["version"],
            mode="individual",
            property_ids=[home["id"]],
            reason="Selección QA",
        ),
    )
    c = send(
        client,
        "POST",
        path + "/assignments",
        admin,
        command(
            version=c["version"], scope="campaign", worker_ids=[worker_id], reason="Responsable QA"
        ),
    )
    c = send(
        client,
        "POST",
        path + "/transition",
        admin,
        command(version=c["version"], status="scheduled"),
    )
    assert any(
        "Campaña editada" in message
        for a in send(client, "GET", "/prevention/alerts", owner)
        for message in a["messages"]
    )
    assert send(client, "GET", "/inspections/panel", worker)["campaign_tasks_pending"] >= 1
    c = send(
        client,
        "POST",
        path + "/transition",
        admin,
        command(version=c["version"], status="in_progress"),
    )
    task = send(client, "GET", path + "/tasks", worker)[0]
    target = "/campaign-tasks/" + task["id"]
    raw = BytesIO()
    Image.new("RGB", (20, 20), "blue").save(raw, format="PNG")
    photo = {"content_type": "image/png", "base64_data": base64.b64encode(raw.getvalue()).decode()}
    request = command(
        version=task["version"], status="partial", note="Evidencia sintética", photo=photo
    )
    send(
        client,
        "POST",
        target + "/result",
        worker,
        {**request, "photo": {**photo, "base64_data": "invalid"}},
        422,
    )
    task = send(client, "POST", target + "/result", worker, request)
    event = send(client, "GET", target + "/history", worker)[0]
    assert event["has_photo"] and event["after"]["status"] == "partial"
    evidence = "/campaign-evidence/" + event["id"]
    assert send(client, "GET", evidence, admin)["content_type"] == "image/jpeg"
    send(client, "GET", evidence, owner, status=404)
    send(client, "GET", evidence, outsider, status=404)
    c = send(client, "GET", path, admin)
    c = send(
        client,
        "POST",
        path + "/targets",
        admin,
        command(version=c["version"], mode="remove", property_ids=[home["id"]], reason="Retiro QA"),
    )
    assert send(client, "GET", path + "/tasks", owner)[0]["status"] == "removed"
    assert send(client, "GET", path + "/tasks", worker) == []
    assert send(client, "GET", path + "/tasks?include_removed=true", admin)[0]["active"] is False
    send(
        client,
        "POST",
        target + "/result",
        worker,
        command(version=task["version"], status="performed"),
        409,
    )
    c = send(
        client,
        "POST",
        path + "/transition",
        admin,
        command(version=c["version"], status="cancelled", reason="Cancelar QA"),
    )
    assert c["status"] == "cancelled"
    assert send(client, "GET", evidence, admin)["content_type"] == "image/jpeg"
    assert send(client, "GET", path + "/history", admin)[0]["after"]["status"] == "cancelled"
