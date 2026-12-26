import base64
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from io import BytesIO
from uuid import uuid4

from PIL import Image
from sqlalchemy import select
from sqlalchemy.orm import Session
from test_phase2 import payload, send
from test_phase2 import world as territory_world

from app.models import Institution, utcnow
from app.prevention_metrics import prevention_state
from app.prevention_models import HomeReview, PointRevision

world = territory_world


def test_prevention_metrics_distinguish_incomplete_current_and_expired():
    now = utcnow()
    review = HomeReview(inventory_revision=2, reviewed_at=now, no_points=False)
    counts = {"risk": 1, "protected": 3, "pending": 1, "eliminated": 9}
    state = prevention_state(counts, 2, review, 7, now)
    assert state["active"] == 5 and state["evaluated_points"] == 4
    assert state["status"] == "risk" and state["risk_percent"] == 25
    assert state["protection_percent"] == 75 and not state["evaluated"]
    counts["pending"] = 0
    state = prevention_state(counts, 2, review, 7, now)
    assert state["evaluated"] and state["status"] == "risk"
    expired = prevention_state(counts, 2, review, 7, now + timedelta(days=7))
    assert expired["review_expired"] and not expired["evaluated"] and expired["status"] == "risk"
    assert expired["current_protected"] == 0 and expired["declared_protection_percent"] == 75


def test_worker_outside_sector_and_review_permissions(client, world):
    home, types = setup_home(
        client, world, "P3 fuera de asignación", -13.995, -75.665, owner="outsider", sector=1
    )
    root = f"/properties/{home['id']}"
    outsider, worker = world["outsider"], world["worker"]
    body = point_body(home, types, status="pending")
    point = send(client, "POST", root + "/points", outsider, body, 201)
    summary = send(client, "GET", root + "/prevention", outsider)
    review = review_body(home, summary)
    send(client, "POST", root + "/reviews", worker, review, 404)
    send(client, "POST", root + "/points", worker, body, 404)
    send(client, "GET", root + "/points/" + point["id"] + "/history", worker, status=404)
    send(client, "GET", root + "/reviews", worker, status=404)
    send(client, "POST", root + "/reviews", outsider, review, 201)
    value = send(client, "GET", root + "/prevention", outsider)
    assert value["review_current"] and not value["evaluated"] and value["status"] == "pending"
    assert value["protection_percent"] is None and len(value["alerts"]) == 1
    assert all(
        a["property_id"] != home["id"] for a in send(client, "GET", "/prevention/alerts", worker)
    )
    assert len(send(client, "GET", root + "/reviews", world["admin"])) == 1


def setup_home(client, world, suffix, lat, lng, owner="owner", sector=0):
    home = send(
        client,
        "POST",
        "/properties",
        world[owner],
        payload(world, suffix, lat=lat, lng=lng, sector=sector),
        201,
    )
    categories = send(client, "GET", "/catalogs?category=water_point_type", world[owner])
    return home, {c["code"]: c["id"] for c in categories}


def point_body(home, types, *, status="risk", name="Tanque QA", space=0):
    return {
        "name": name,
        "type_id": types["tank"],
        "space_id": home["spaces"][space]["id"],
        "status": status,
        "notes": "Dato ficticio",
        "request_id": str(uuid4()),
    }


def review_body(home, summary, empty=False):
    return {
        "request_id": str(uuid4()),
        "inventory_revision": summary["inventory_revision"],
        "space_ids": [s["id"] for s in home["spaces"] if s["active"]],
        "no_points": empty,
    }


def test_tutorial_is_per_user_persistent_and_idempotent(client, world):
    for role in ("owner", "neighbor"):
        assert not send(client, "GET", "/prevention/tutorial", world[role])["completed"]
    for _ in range(2):
        assert send(client, "POST", "/prevention/tutorial/complete", world["owner"])["completed"]
    assert send(client, "GET", "/prevention/tutorial", world["owner"])["completed"]
    assert not send(client, "GET", "/prevention/tutorial", world["neighbor"])["completed"]


def test_inventory_correction_revision_idempotence_and_photo(client, world, test_engine):
    home, types = setup_home(client, world, "P3 inventario", -13.997, -75.697)
    root = f"/properties/{home['id']}"
    h = world["owner"]
    initial = send(client, "GET", root + "/prevention", h)
    assert initial["status"] == "not_evaluated" and initial["protection_percent"] is None
    raw = BytesIO()
    Image.new("RGB", (30, 30), "blue").save(raw, format="PNG")
    body = point_body(home, types)
    body["photo"] = {
        "content_type": "image/png",
        "base64_data": base64.b64encode(raw.getvalue()).decode(),
    }
    first = send(client, "POST", root + "/points", h, body, 201)
    assert send(client, "POST", root + "/points", h, body, 201)["id"] == first["id"]
    send(client, "POST", root + "/points", h, {**body, "name": "changed"}, 409)
    point = root + "/points/" + first["id"]
    second = send(
        client,
        "POST",
        root + "/points",
        h,
        {
            **point_body(home, types, status="pending", name="Maceta QA", space=1),
            "type_id": types["pot"],
        },
        201,
    )
    summary = send(client, "GET", root + "/prevention", h)
    assert summary["active"] == 2 and summary["risk"] == 1 and summary["pending"] == 1
    assert summary["status"] == "risk" and summary["protection_percent"] == 0
    edit = {**point_body(home, types, status="protected"), "version": 1}
    send(client, "PUT", point, h, edit, 422)
    edit["action_note"] = "Se colocó una tapa (QA)"
    corrected = send(client, "PUT", point, h, edit)
    assert corrected["version"] == 2 and corrected["verification"] == "not_verified"
    assert send(client, "PUT", point, h, edit)["version"] == 2
    send(client, "PUT", point, h, {**edit, "request_id": str(uuid4())}, 409)
    trail = send(client, "GET", point + "/history", h)
    assert [e["version"] for e in trail] == [2, 1]
    assert trail[0]["before"]["status"] == "risk" and trail[0]["after"]["status"] == "protected"
    assert trail[1]["has_photo"] and trail[0]["note"] == edit["action_note"]
    photo_path = point + f"/history/{trail[1]['id']}/photo"
    photo = send(client, "GET", photo_path, h)
    assert photo["content_type"] == "image/jpeg"
    with Image.open(BytesIO(base64.b64decode(photo["base64_data"]))) as image:
        assert image.size == (30, 30) and not image.getexif()
    for other in ("neighbor", "outsider"):
        for endpoint in (root + "/prevention", root + "/points", point + "/history", photo_path):
            send(client, "GET", endpoint, world[other], status=404)
    for role in ("worker", "admin"):
        assert send(client, "GET", root + "/prevention", world[role])["protected"] == 1
    removed = send(
        client,
        "PUT",
        root + "/points/" + second["id"],
        h,
        {
            **point_body(home, types, status="eliminated", name="Maceta QA", space=1),
            "type_id": types["pot"],
            "version": 1,
            "action_note": "Retirado (QA)",
        },
    )
    assert removed["status"] == "eliminated"
    assert len(send(client, "GET", root + "/points", h)) == 1
    assert len(send(client, "GET", root + "/points?include_eliminated=true", h)) == 2
    summary = send(client, "GET", root + "/prevention", h)
    assert summary["active"] == 1 and summary["eliminated"] == 1
    with Session(test_engine) as db:
        assert (
            len(
                list(db.scalars(select(PointRevision).where(PointRevision.point_id == first["id"])))
            )
            == 2
        )


def test_review_expiry_empty_house_and_aggregate(client, world, test_engine):
    home, types = setup_home(client, world, "P3 revisión", -13.996, -75.696)
    h = world["owner"]
    root = f"/properties/{home['id']}"
    summary = send(client, "GET", root + "/prevention", h)
    body = review_body(home, summary, empty=True)
    send(client, "POST", root + "/reviews", h, {**body, "space_ids": []}, 422)
    send(client, "POST", root + "/reviews", h, {**body, "no_points": False}, 422)
    empty = send(client, "POST", root + "/reviews", h, body, 201)
    assert send(client, "POST", root + "/reviews", h, body, 201)["id"] == empty["id"]
    value = send(client, "GET", root + "/prevention", h)
    assert (
        value["status"] == "no_points"
        and value["evaluated"]
        and value["protection_percent"] is None
    )
    point = send(
        client, "POST", root + "/points", h, point_body(home, types, status="protected"), 201
    )
    changed = send(client, "GET", root + "/prevention", h)
    assert changed["status"] == "pending" and changed["review_changed"] and not changed["evaluated"]
    send(client, "POST", root + "/reviews", h, {**body, "request_id": str(uuid4())}, 409)
    reviewed = send(client, "POST", root + "/reviews", h, review_body(home, changed), 201)
    value = send(client, "GET", root + "/prevention", h)
    assert (
        value["status"] == "protected"
        and value["protection_percent"] == 100
        and value["alerts"] == []
    )
    with Session(test_engine) as db:
        db.get(HomeReview, reviewed["id"]).reviewed_at = utcnow() - timedelta(days=8)
        db.get(HomeReview, empty["id"]).reviewed_at = utcnow() - timedelta(days=9)
        db.get(Institution, 1).review_days = 7
        db.commit()
    value = send(client, "GET", root + "/prevention", h)
    assert (
        value["review_expired"]
        and value["status"] == "pending"
        and value["protection_percent"] == 0
    )
    alerts = send(client, "GET", "/prevention/alerts", h)
    assert any(
        "vencido" in m for a in alerts if a["property_id"] == home["id"] for m in a["messages"]
    )
    send(client, "POST", root + "/reviews", h, review_body(home, value), 201)
    assert not send(client, "GET", root + "/prevention", h)["alerts"]
    sector = world["sectors"][0]["id"]
    result = send(client, "GET", f"/territory/map?sector_id={sector}&layer=sectors", h)
    s = result["sectors"][0]
    assert s["evaluated"] >= 1 and s["current_protected"] >= 1 and not result["markers"]
    assert all("point_id" not in str(v) for v in result.values())
    # Cannot delete the referenced space; transaction keeps the property and point intact.
    update = {
        k: home[k]
        for k in (
            "sector_id",
            "address",
            "reference",
            "latitude",
            "longitude",
            "location_source",
            "property_type_id",
            "floors",
            "version",
        )
    }
    update["reason"] = "QA espacio"
    update["spaces"] = [
        {k: s[k] for k in ("id", "name", "floor", "type_id")}
        for s in home["spaces"]
        if s["id"] != point["space_id"]
    ]
    send(client, "PUT", root, h, update, 409)


def test_concurrent_retry_validation_and_consent(client, world):
    home, types = setup_home(client, world, "P3 retry", -13.994, -75.694)
    neighbor, _ = setup_home(client, world, "P3 vecino", -13.993, -75.693, owner="neighbor")
    root = f"/properties/{home['id']}"
    h = world["owner"]
    body = point_body(home, types)
    send(
        client, "POST", root + "/points", h, {**body, "space_id": neighbor["spaces"][0]["id"]}, 422
    )
    send(client, "POST", root + "/points", h, {**body, "type_id": world["types"]["home"]}, 422)
    send(
        client,
        "POST",
        root + "/points",
        h,
        {**body, "photo": {"content_type": "image/png", "base64_data": "not-valid"}},
        422,
    )
    with ThreadPoolExecutor(max_workers=2) as executor:
        values = list(
            executor.map(lambda _: send(client, "POST", root + "/points", h, body, 201), range(2))
        )
    assert values[0]["id"] == values[1]["id"]
    assert send(client, "GET", root + "/prevention", h)["active"] == 1
    shared = send(
        client, "PATCH", root + "/share", h, {"share_location": True, "version": home["version"]}
    )

    def marker():
        result = send(client, "GET", "/territory/map", world["neighbor"])
        return next(
            m
            for m in result["markers"]
            if m["latitude"] == home["latitude"] and m["kind"] == "shared"
        )

    assert set(marker()) == {"latitude", "longitude", "kind"}
    shared = send(
        client,
        "PATCH",
        root + "/share",
        h,
        {"share_location": True, "share_prevention": True, "version": shared["version"]},
    )
    assert marker()["prevention_status"] == "risk" and "id" not in marker()
    send(
        client, "PATCH", root + "/share", h, {"share_location": False, "version": shared["version"]}
    )
    assert all(
        m["latitude"] != home["latitude"]
        for m in send(client, "GET", "/territory/map", world["neighbor"])["markers"]
    )
