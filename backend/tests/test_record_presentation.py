"""Regression checks for the Spanish presentation and record pagination addendum."""

from base64 import b64decode
from io import BytesIO
from zipfile import ZipFile

from sqlalchemy.orm import Session
from test_phase2 import payload, send
from test_phase2 import world as territory_world

from app.models import AuditEvent, utcnow
from app.report_datasets import report_state_label

world = territory_world


def test_property_history_preserves_order_permissions_and_all_records(client, world, test_engine):
    home = send(client, "POST", "/properties", world["owner"], payload(world, "Paginación"), 201)
    path = f"/properties/{home['id']}/history"
    happened = utcnow()
    with Session(test_engine) as db:
        for i in range(23):
            db.add(
                AuditEvent(
                    action=f"qa.event_{i:02d}",
                    entity="property",
                    entity_id=home["id"],
                    actor_role="system",
                    occurred_at=happened,
                )
            )
        db.commit()
    all_events = send(client, "GET", path, world["admin"])
    assert len(all_events) >= 24
    pages = [
        send(client, "GET", f"{path}?offset={n}&limit=10", world["worker"])
        for n in range(0, len(all_events), 10)
    ]
    assert [event for page in pages for event in page] == all_events
    assert all(len(page) <= 10 for page in pages)
    assert send(client, "GET", f"{path}?offset=100&limit=10", world["owner"]) == []
    assert send(client, "GET", f"{path}?offset=10&limit=11", world["owner"]) == all_events[10:21]
    for query in ("limit=0", "limit=101", "offset=-1"):
        send(client, "GET", f"{path}?{query}", world["admin"], status=422)
    send(client, "GET", f"{path}?offset=10&limit=10", world["neighbor"], status=404)
    send(client, "GET", f"{path}?offset=10&limit=10", world["outsider"], status=404)


def test_report_labels_and_metadata_in_spanish(client, world):
    assert report_state_label("inspections", "completed") == "Realizada"
    assert report_state_label("campaigns", "partial") == "Visita sin completar"
    assert report_state_label("cases", "partial") == "Verificado parcialmente"
    out = send(
        client, "POST", "/admin/reports/homes/export?format=xlsx&status=active", world["admin"]
    )
    with ZipFile(BytesIO(b64decode(out["data"]))) as archive:
        sheet = archive.read("xl/worksheets/sheet2.xml").decode()
        for label in (
            "Sector",
            "Trabajador",
            "Desde",
            "Hasta",
            "Estado",
            "Activo",
            "Campaña",
            "Ronda",
            "Zona horaria",
        ):
            assert label in sheet
        for code in ("date_from", "date_to", ">status<", ">active<"):
            assert code not in sheet
    out = send(
        client, "POST", "/admin/reports/homes/export?format=pdf&status=active", world["admin"]
    )
    pdf = b64decode(out["data"])
    assert b"Estado: Activo" in pdf


def test_active_worker_filter(client, world):
    result = send(client, "GET", "/admin/users?role=worker&active=true&limit=11", world["admin"])
    assert result and all(u["role"] == "worker" and u["active"] for u in result)
    assert send(client, "GET", "/admin/users?role=worker&active=false", world["admin"]) == []
    send(client, "GET", "/admin/users?role=worker&active=true", world["owner"], status=403)
