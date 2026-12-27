"""TP-09: independent expected counts, permissions, exports and actor history."""

from base64 import b64decode
from datetime import datetime, timedelta
from io import BytesIO
from xml.etree import ElementTree as ET
from zipfile import ZipFile
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.orm import Session
from test_phase2 import send
from test_phase2 import world as territory_world
from test_phase3 import point_body, review_body, setup_home
from test_phase5 import report_body

from app.models import User

world = territory_world
NS = {"s": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}


def test_dashboard_and_reports(client, world, test_engine):
    admin, owner, worker = (world[k] for k in ("admin", "owner", "worker"))
    a, b = (s["id"] for s in world["sectors"])
    home, types = setup_home(client, world, "TP09 A", -13.998, -75.698)
    home2, _ = setup_home(client, world, "TP09 B", -13.994, -75.665, sector=1)
    root = f"/properties/{home['id']}"
    send(client, "POST", root + "/points", worker, point_body(home, types, status="risk"), 201)
    send(
        client,
        "POST",
        root + "/points",
        worker,
        point_body(home, types, status="protected", name="=1+2"),
        201,
    )
    send(
        client,
        "POST",
        root + "/reviews",
        worker,
        review_body(home, send(client, "GET", root + "/prevention", worker)),
        201,
    )
    send(
        client,
        "POST",
        f"/properties/{home2['id']}/reviews",
        owner,
        review_body(
            home2, send(client, "GET", f"/properties/{home2['id']}/prevention", owner), True
        ),
        201,
    )
    send(client, "POST", "/cases", owner, report_body(home, 3), 201)
    day = datetime.now(ZoneInfo("America/Lima")).date()
    today = day.isoformat()
    past = (day - timedelta(days=1)).isoformat()
    dashboard = send(client, "GET", "/admin/dashboard", admin)
    assert dashboard["snapshot"]["registered"] == 2
    assert dashboard["snapshot"]["evaluated"] == 2
    assert dashboard["snapshot"]["active"] == 2
    assert dashboard["snapshot"]["protection_percent"] == 50
    assert dashboard["snapshot"]["coverage_percent"] == 100
    assert dashboard["cases"] is None
    assert dashboard["trend"][0]["reviews"] == 2
    assert (
        send(client, "GET", f"/admin/dashboard?sector_id={a}", admin)["snapshot"]["registered"] == 1
    )
    assert send(client, "GET", f"/admin/dashboard?sector_id={b}", admin)["snapshot"]["active"] == 0
    assert send(client, "GET", f"/admin/dashboard?date_to={past}", admin)["trend"] == []
    assert send(
        client, "GET", f"/admin/dashboard?date_from={today}&date_to={past}", admin, status=422
    )
    for role in (owner, worker):
        send(client, "GET", "/admin/dashboard", role, status=403)
        send(client, "POST", "/admin/reports/homes/export?format=xlsx", role, status=403)
    send(client, "GET", "/admin/reports/cases", admin, status=403)
    send(client, "POST", "/admin/reports/cases/export?format=pdf", admin, status=403)
    with Session(test_engine) as db:
        u = db.scalar(select(User).where(User.email == "admin@example.com"))
        u.case_access = True
        db.commit()
    cases = send(
        client,
        "GET",
        f"/admin/reports/cases?sector_id={a}&date_from={today}&date_to={today}",
        admin,
    )
    assert cases["totals"] == {"Viviendas": 1, "Declarados": 3, "Verificados": 0, "Pendientes": 3}
    assert home["id"] not in str(cases) and home["code"] not in str(cases)
    worker_id = send(client, "GET", "/auth/me", worker)["id"]
    workers = send(
        client,
        "GET",
        f"/admin/reports/workers?worker_id={worker_id}&sector_id={a}&date_from={today}",
        admin,
    )
    assert workers["total"] == 1
    row = dict(zip(workers["columns"], workers["rows"][0], strict=True))
    assert row["Cambios de puntos"] == 2 and row["Revisiones"] == 1
    assert (
        send(client, "GET", f"/admin/reports/workers?worker_id={worker_id}&date_to={past}", admin)[
            "rows"
        ][0][8]
        == 0
    )
    for kind in ("homes", "points", "inspections", "followups", "workers", "campaigns", "cases"):
        path = f"/admin/reports/{kind}"
        preview = send(client, "GET", path, admin)
        filtered = send(client, "GET", f"{path}?limit=1", admin)
        assert filtered["total"] == preview["total"]
        assert filtered["rows"] == preview["rows"][:1]
        out = send(client, "POST", path + "/export?format=xlsx", admin)
        with ZipFile(BytesIO(b64decode(out["data"]))) as z:
            assert z.testzip() is None
            sheet = ET.fromstring(z.read("xl/worksheets/sheet1.xml"))
            assert len(sheet.findall(".//s:row", NS)) == preview["total"] + 1
            assert not sheet.findall(".//s:f", NS)
            parsed = []
            for item in sheet.findall(".//s:row", NS):
                parsed.append(
                    [
                        c.findtext("s:is/s:t", default="", namespaces=NS)
                        if c.attrib.get("t") == "inlineStr"
                        else c.findtext("s:v", namespaces=NS)
                        for c in item
                    ]
                )
            assert parsed[0] == preview["columns"]
            assert parsed[1:] == [
                [str(v) if v is not None else "" for v in row] for row in preview["rows"]
            ]
            if kind == "cases":
                assert home["id"].encode() not in z.read("xl/worksheets/sheet1.xml")
        out = send(client, "POST", path + "/export?format=pdf", admin)
        pdf = b64decode(out["data"])
        assert pdf.startswith(b"%PDF-1.4") and pdf.endswith(b"%%EOF\n")
        xref = int(pdf.split(b"startxref\n")[-1].splitlines()[0])
        assert pdf[xref : xref + 4] == b"xref"
        assert b"Responsable:" in pdf
    audit = send(
        client,
        "GET",
        f"/admin/audit?action=report.exported&actor=Admin&entity=export&date_from={today}",
        admin,
    )
    assert len(audit) == 14
    assert all(e["actor_name"] and e["source"] for e in audit)
    assert all("Declarados" not in str(e) and home["id"] not in str(e) for e in audit)


def test_operational_counts_and_round_filters(client, world, test_engine):
    from uuid import uuid4

    from app.campaign_models import (
        Campaign,
        CampaignAssignment,
        CampaignEvent,
        CampaignRound,
        CampaignSector,
        CampaignTarget,
        CampaignTask,
    )
    from app.inspection_models import FollowUp, Inspection
    from app.models import utcnow

    admin, worker = world["admin"], world["worker"]
    home, _ = setup_home(client, world, "TP09 operativo", -13.993, -75.693)
    a = world["sectors"][0]["id"]
    wid = send(client, "GET", "/auth/me", worker)["id"]
    aid = send(client, "GET", "/auth/me", admin)["id"]
    day = datetime.now(ZoneInfo("America/Lima")).date()
    tomorrow = day + timedelta(days=1)
    with Session(test_engine, expire_on_commit=False) as db:
        visit = Inspection(
            property_id=home["id"],
            sector_id=a,
            worker_id=wid,
            schedule_date=day,
            status="completed",
            created_by=aid,
            finished_by=wid,
            finished_at=utcnow(),
        )
        campaign = Campaign(
            name="TP09 campaña",
            reason="Prueba",
            start_date=day,
            end_date=tomorrow,
            status="in_progress",
            created_by=aid,
        )
        db.add_all([visit, campaign])
        db.flush()
        db.add(
            FollowUp(
                inspection_id=visit.id,
                property_id=home["id"],
                worker_id=wid,
                finding="Ficticio",
                recommendation="Ficticia",
                responsibility="worker",
                due_date=day,
                created_by=wid,
            )
        )
        db.add(CampaignSector(campaign_id=campaign.id, sector_id=a))
        target = CampaignTarget(
            campaign_id=campaign.id,
            property_id=home["id"],
            sector_id=a,
            latitude=-13.993,
            longitude=-75.693,
            address="Ficticia",
        )
        r1 = CampaignRound(campaign_id=campaign.id, number=1, name="Primera", schedule_date=day)
        r2 = CampaignRound(
            campaign_id=campaign.id, number=2, name="Segunda", schedule_date=tomorrow
        )
        db.add_all([target, r1, r2])
        db.flush()
        t1 = CampaignTask(
            round_id=r1.id,
            target_id=target.id,
            status="performed",
            executor_id=wid,
            executed_at=utcnow(),
        )
        t2 = CampaignTask(round_id=r2.id, target_id=target.id)
        db.add_all([t1, t2])
        db.flush()
        db.add_all(
            [
                CampaignAssignment(task_id=t1.id, worker_id=wid),
                CampaignAssignment(task_id=t2.id, worker_id=wid),
            ]
        )
        db.add(
            CampaignEvent(
                campaign_id=campaign.id,
                task_id=t1.id,
                actor_id=wid,
                actor_role="worker",
                request_id=str(uuid4()),
                request_hash="a" * 64,
                kind="result",
                after={"status": "closed"},
            )
        )
        db.commit()
    path = "/admin/reports/campaigns"
    preview = send(client, "GET", f"{path}?campaign_id={campaign.id}", admin)
    assert preview["totals"] == {"Tareas": 2, "Realizadas": 1, "Sin realizar": 1, "Avance %": 50}
    assert send(client, "GET", f"{path}?round_id={r1.id}", admin)["totals"]["Avance %"] == 100
    assert send(client, "GET", f"{path}?round_id={r2.id}", admin)["totals"]["Avance %"] == 0
    assert (
        send(client, "GET", f"{path}?campaign_id={campaign.id}&date_from={tomorrow}", admin)[
            "total"
        ]
        == 1
    )
    opts = send(client, "GET", "/admin/report-options", admin)
    assert any(c["id"] == campaign.id and len(c["rounds"]) == 2 for c in opts["campaigns"])
    d = send(client, "GET", f"/admin/dashboard?sector_id={a}&date_from={day}&date_to={day}", admin)
    assert d["tasks"] == {"performed": 1} and d["visits"] == {"completed": 1}
    s = send(
        client,
        "GET",
        f"/admin/reports/workers?worker_id={wid}&sector_id={a}&date_from={day}&date_to={day}",
        admin,
    )
    row = dict(zip(s["columns"], s["rows"][0], strict=True))
    assert row["Visitas asignadas"] == 1 and row["Visitas observadas"] == 1
    assert row["Pendientes"] == 1 and row["Tareas campaña"] == 1
    assert row["Fumigaciones vigentes"] == 1 and row["Incidencias campaña"] == 1
    assert (
        send(client, "GET", f"/admin/reports/inspections?worker_id={wid}&status=completed", admin)[
            "total"
        ]
        == 1
    )
    assert (
        send(client, "GET", f"/admin/reports/followups?worker_id={wid}&date_to={day}", admin)[
            "total"
        ]
        == 1
    )
    for rid, expected in ((r1.id, "performed"), (r2.id, "pending")):
        result = send(
            client, "GET", f"/campaigns/{campaign.id}/map?round_id={rid}&sector_id={a}", admin
        )
        assert [p["campaign_status"] for p in result["markers"] if p["id"]] == [expected]
    history = send(
        client,
        "GET",
        f"/territory/map?layer=inspections&sector_id={a}&date_from={day}&date_to={day}",
        admin,
    )
    assert any(
        m["id"] == home["id"] and m["inspection_status"] == "completed" for m in history["markers"]
    )
    assert not send(client, "GET", f"/territory/map?layer=inspections&date_from={tomorrow}", admin)[
        "markers"
    ]
    send(client, "GET", f"/territory/map?layer=cases&date_from={day}", world["owner"], status=403)


def test_reporting_load_200_homes_1000_points(client, world, test_engine, monkeypatch):
    from time import perf_counter, process_time
    from uuid import uuid4

    from app.campaign_models import (
        Campaign,
        CampaignRound,
        CampaignSector,
        CampaignTarget,
        CampaignTask,
    )
    from app.case_models import CaseReport
    from app.models import CatalogItem, Sector, uid, utcnow
    from app.prevention_models import HomeReview, WaterPoint
    from app.territory_models import Property, PropertySpace

    admin = world["admin"]
    aid = send(client, "GET", "/auth/me", admin)["id"]
    wid = send(client, "GET", "/auth/me", world["worker"])["id"]
    day = datetime.now(ZoneInfo("America/Lima")).date()
    sid = uid()
    with Session(test_engine, expire_on_commit=False) as db:
        sector = Sector(id=sid, name="Carga sintética", code="TP09LOAD")
        db.add(sector)
        db.flush()
        type_id = db.scalar(
            select(CatalogItem.id).where(CatalogItem.category == "water_point_type")
        )
        campaign = Campaign(
            name="Carga QA",
            reason="Prueba",
            start_date=day,
            end_date=day + timedelta(days=1),
            status="in_progress",
            created_by=aid,
        )
        db.add(campaign)
        db.flush()
        db.add(CampaignSector(campaign_id=campaign.id, sector_id=sid))
        rounds = [
            CampaignRound(
                id=uid(),
                campaign_id=campaign.id,
                number=i + 1,
                name=f"Ronda {i + 1}",
                schedule_date=day + timedelta(days=i),
            )
            for i in range(2)
        ]
        db.add_all(rounds)
        db.flush()
        homes, spaces, targets, points, reviews, tasks, cases = [], [], [], [], [], [], []
        for i in range(200):
            pid, space, target_id = uid(), uid(), uid()
            homes.append(
                Property(
                    id=pid,
                    code=f"LOAD-{i:04}",
                    sector_id=sid,
                    property_type_id=world["types"]["home"],
                    address=f"Sintética {i}",
                    address_key=f"sintetica {i}",
                    latitude=-14 + i / 10000,
                    longitude=-75.7,
                    location_source="manual",
                    floors=1,
                    request_id=str(uuid4()),
                    created_by=aid,
                    updated_by=aid,
                )
            )
            spaces.append(
                PropertySpace(
                    id=space,
                    property_id=pid,
                    type_id=world["spaces"]["patio"],
                    name="Patio",
                    floor=1,
                    created_by=aid,
                    updated_by=aid,
                )
            )
            targets.append(
                CampaignTarget(
                    id=target_id,
                    campaign_id=campaign.id,
                    property_id=pid,
                    sector_id=sid,
                    latitude=-14 + i / 10000,
                    longitude=-75.7,
                    address=f"Sintética {i}",
                )
            )
            states = [
                "risk",
                "risk",
                "protected",
                "protected",
                "protected" if i < 100 else "pending",
            ]
            points.extend(
                WaterPoint(
                    property_id=pid,
                    space_id=space,
                    type_id=type_id,
                    name=f"Punto {j}",
                    status=state,
                    created_by=aid,
                    updated_by=aid,
                )
                for j, state in enumerate(states)
            )
            if i < 100:
                reviews.append(
                    HomeReview(
                        property_id=pid,
                        actor_id=wid,
                        actor_role="worker",
                        request_id=str(uuid4()),
                        request_hash="a" * 64,
                        inventory_revision=1,
                        spaces=[],
                        counts={"risk": 2, "protected": 3, "pending": 0, "eliminated": 0},
                        no_points=False,
                    )
                )
            for j, r in enumerate(rounds):
                performed = j == 0 and i < 100
                tasks.append(
                    CampaignTask(
                        round_id=r.id,
                        target_id=target_id,
                        status="performed" if performed else "pending",
                        executor_id=wid if performed else None,
                        executed_at=utcnow() if performed else None,
                    )
                )
            if i < 10:
                cases.append(
                    CaseReport(
                        property_id=pid,
                        diagnosis_date=day,
                        quantity=2,
                        source="household",
                        privacy_ack=True,
                        created_by=aid,
                    )
                )
        for batch in (homes, spaces, targets, points, reviews, tasks, cases):
            db.add_all(batch)
            db.flush()
        db.commit()
    timings = {}

    def measure(name, path):
        wall, cpu = perf_counter(), process_time()
        result = send(client, "GET", path, admin)
        timings[name] = (round(perf_counter() - wall, 3), round(process_time() - cpu, 3))
        return result

    d = measure("dashboard", f"/admin/dashboard?sector_id={sid}")
    s = d["snapshot"]
    assert (
        s["registered"],
        s["evaluated"],
        s["active"],
        s["risk"],
        s["protected"],
        s["pending"],
    ) == (200, 100, 1000, 400, 500, 100)
    assert (
        s["coverage_percent"] == 50
        and s["protection_percent"] == 33.3
        and s["risk_percent"] == 44.4
    )
    assert d["tasks"] == {"performed": 100, "pending": 300}
    assert len(measure("mapa", f"/territory/map?sector_id={sid}")["markers"]) == 200
    p = measure("puntos", f"/admin/reports/points?sector_id={sid}")
    assert p["total"] == 1000 and len(p["rows"]) == 30
    p = measure("ronda", f"/campaigns/{campaign.id}/map?round_id={rounds[0].id}&sector_id={sid}")
    assert len(p["tasks"]) == 100 and p["has_more"]
    start, cpu = perf_counter(), process_time()
    out = send(client, "POST", f"/admin/reports/points/export?format=xlsx&sector_id={sid}", admin)
    timings["xlsx"] = (round(perf_counter() - start, 3), round(process_time() - cpu, 3))
    with ZipFile(BytesIO(b64decode(out["data"]))) as z:
        assert (
            len(ET.fromstring(z.read("xl/worksheets/sheet1.xml")).findall(".//s:row", NS)) == 1001
        )
    monkeypatch.setattr("app.report_datasets.MAX_EXPORT", 999)
    send(
        client,
        "POST",
        f"/admin/reports/points/export?format=xlsx&sector_id={sid}",
        admin,
        status=422,
    )
    print("Carga TP09 (segundos pared/CPU del proceso):", timings)
