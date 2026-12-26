from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

import pytest
from sqlalchemy import select
from sqlalchemy.orm import Session
from test_phase1 import API, create_worker, login, signup

from app.geometry import contains, validate_polygon
from app.models import AuditEvent
from app.territory_models import PropertySpace


def polygon(x=-75.7, y=-14.0, delta=0.01):
    return {
        "type": "Polygon",
        "coordinates": [[[x, y], [x + delta, y], [x + delta, y + delta], [x, y + delta], [x, y]]],
    }


def test_polygon_validation():
    boundary = validate_polygon(polygon())
    assert contains(boundary, -13.995, -75.695)
    assert contains(boundary, -14, -75.7)
    assert not contains(boundary, -13.98, -75.695)
    for bad in [
        {"type": "Polygon", "coordinates": [[[0, 0], [1, 1], [1, 0], [0, 1], [0, 0]]]},
        {"type": "Polygon", "coordinates": [[[0, 0], [1, 0], [2, 0], [0, 0]]]},
        {"type": "Polygon", "coordinates": [[[0, 0], [1, 0], [1, 1], [0, 1]]]},
        {"type": "Polygon", "coordinates": [[[0, 0], [181, 0], [1, 1], [0, 0]]]},
        {"type": "Polygon", "coordinates": [[[0, 0], [1, 0], [1, 1], [0, 0]], []]},
    ]:
        with pytest.raises(ValueError):
            validate_polygon(bad)


@pytest.fixture(scope="module")
def world(client):
    admin = login(client, "admin@example.com")
    headers = {}
    for role in ("owner", "neighbor", "outsider"):
        mail = f"{role}@example.com"
        signup(client, mail)
        headers[role] = login(client, mail)
    worker, headers["worker"] = create_worker(client, admin, "territory-worker@example.com")
    sectors = []
    for i, x in enumerate((-75.7, -75.67)):
        r = client.post(
            API + "/sectors",
            headers=admin,
            json={"name": f"Sector QA {i}", "code": f"QA{i}", "boundary": polygon(x)},
        )
        assert r.status_code == 201, r.text
        sectors.append(r.json())
    assert (
        client.put(
            API + f"/admin/users/{worker['id']}/sectors",
            headers=admin,
            json={"sector_ids": [sectors[0]["id"]]},
        ).status_code
        == 200
    )
    catalogs = client.get(API + "/catalogs", headers=admin).json()
    types = {item["code"]: item["id"] for item in catalogs if item["category"] == "property_type"}
    spaces = {item["code"]: item["id"] for item in catalogs if item["category"] == "space_type"}
    return {"admin": admin, **headers, "sectors": sectors, "types": types, "spaces": spaces}


def payload(world, suffix, lat=-13.998, lng=-75.698, sector=0, source="manual"):
    return {
        "request_id": str(uuid4()),
        "sector_id": world["sectors"][sector]["id"],
        "address": f"Dirección sintética {suffix}",
        "reference": "Referencia ficticia",
        "latitude": lat,
        "longitude": lng,
        "location_source": source,
        "property_type_id": world["types"]["home"],
        "floors": 2,
        "spaces": [
            {"type_id": world["spaces"]["patio"], "name": "Patio", "floor": 1},
            {"type_id": world["spaces"]["other"], "name": "Lavadero", "floor": 2},
        ],
    }


def send(client, verb, path, headers, body=None, status=200):
    result = client.request(verb, API + path, headers=headers, json=body)
    assert result.status_code == status, result.text
    return result.json() if result.content else None


def test_registration_persistence_and_territorial_permissions(client, world):
    data = payload(world, "A", source="gps")
    own = send(client, "POST", "/properties", world["owner"], data, 201)
    assert own["location_source"] == "gps" and own["floors"] == 2 and len(own["spaces"]) == 2
    same = send(client, "POST", "/properties", world["owner"], data, 201)
    assert own["id"] == same["id"]
    other = send(
        client,
        "POST",
        "/properties",
        world["admin"],
        payload(world, "B", lng=-75.668, sector=1),
        201,
    )
    for h in (world["admin"], world["worker"], world["owner"]):
        detail = send(client, "GET", f"/properties/{own['id']}", h)
        assert detail["latitude"] == own["latitude"]
    assert send(client, "GET", "/properties", world["outsider"]) == []
    for h, forbidden in [(world["outsider"], own), (world["worker"], other)]:
        send(client, "GET", f"/properties/{forbidden['id']}", h, status=404)
        send(client, "GET", f"/properties/{forbidden['id']}/history", h, status=404)
    send(
        client,
        "POST",
        "/properties",
        world["worker"],
        payload(world, "bad", lng=-75.665, sector=1),
        403,
    )
    send(client, "POST", "/properties", world["owner"], payload(world, "bad", lat=-13.98), 422)
    invalid = payload(world, "bad", lat=-13.996, lng=-75.696)
    invalid["spaces"][0]["floor"] = 3
    send(client, "POST", "/properties", world["owner"], invalid, 422)
    assert client.get(API + "/properties").status_code == 401


def test_duplicate_and_link_private(client, world):
    p = payload(world, "Vínculo", lat=-13.997, lng=-75.697)
    own = send(client, "POST", "/properties", world["owner"], p, 201)
    p["request_id"] = str(uuid4())
    loc = {k: p[k] for k in ("sector_id", "address", "latitude", "longitude")}
    matches = send(client, "POST", "/properties/check-location", world["neighbor"], loc)
    assert matches["possible_duplicate"] and set(matches) == {
        "possible_duplicate",
        "overlapping_sectors",
    }
    conflict = send(client, "POST", "/properties", world["neighbor"], p, 409)
    assert conflict["error"]["code"] == "possible_duplicate" and own["id"] not in str(conflict)
    pending = send(client, "POST", "/household-links/locate", world["neighbor"], loc, 201)
    assert "property_id" not in pending and "code" not in pending and "address" not in pending
    send(client, "GET", f"/properties/{own['id']}", world["neighbor"], status=404)
    send(
        client,
        "PATCH",
        f"/household-links/{pending['id']}",
        world["neighbor"],
        {"status": "approved", "reason": "Fraude"},
        403,
    )
    send(
        client,
        "PATCH",
        f"/household-links/{pending['id']}",
        world["admin"],
        {"status": "rejected", "reason": "Prueba de rechazo"},
    )
    send(client, "GET", f"/properties/{own['id']}", world["neighbor"], status=404)
    pending = send(
        client, "POST", "/household-links", world["neighbor"], {"code": own["code"]}, 201
    )
    send(
        client,
        "PATCH",
        f"/household-links/{pending['id']}",
        world["admin"],
        {"status": "approved", "reason": "Vínculo verificado"},
    )
    allowed = send(client, "GET", f"/properties/{own['id']}", world["neighbor"])
    assert "residents" not in allowed
    send(
        client,
        "PATCH",
        f"/household-links/{pending['id']}",
        world["admin"],
        {"status": "revoked", "reason": "Retiro solicitado"},
    )
    send(client, "GET", f"/properties/{own['id']}", world["neighbor"], status=404)


def test_community_consent_and_filters(client, world):
    other = send(
        client,
        "POST",
        "/properties",
        world["neighbor"],
        payload(world, "Vecina", lat=-13.996, lng=-75.696),
        201,
    )
    sector_id = world["sectors"][0]["id"]

    def map_for(h, layer="properties"):
        return send(client, "GET", f"/territory/map?sector_id={sector_id}&layer={layer}", h)

    before = map_for(world["owner"])
    assert all(m.get("id") != other["id"] for m in before["markers"])
    assert len(map_for(world["outsider"])["sectors"]) == 0
    shared = send(
        client,
        "PATCH",
        f"/properties/{other['id']}/share",
        world["neighbor"],
        {"version": other["version"], "share_location": True},
    )
    markers = map_for(world["owner"])["markers"]
    public = [m for m in markers if m["kind"] == "shared"]
    assert public == [
        {"latitude": other["latitude"], "longitude": other["longitude"], "kind": "shared"}
    ]
    assert map_for(world["owner"], "sectors")["markers"] == []
    assert len(map_for(world["worker"])["sectors"]) == 1
    send(
        client,
        "PATCH",
        f"/properties/{other['id']}/share",
        world["admin"],
        {"version": shared["version"], "share_location": True},
        403,
    )
    send(
        client,
        "PATCH",
        f"/properties/{other['id']}/share",
        world["neighbor"],
        {"version": shared["version"], "share_location": False},
    )
    assert not any(m["kind"] == "shared" for m in map_for(world["owner"])["markers"])
    assert map_for(world["owner"])["sectors"][0]["evaluated"] == 0


def test_spaces_version_archive_and_boundary(client, world, test_engine):
    body = payload(world, "Espacios", lat=-13.995, lng=-75.695)
    value = send(client, "POST", "/properties", world["owner"], body, 201)
    pid = value["id"]
    space = value["spaces"][0]
    body.pop("request_id")
    body.update(
        version=value["version"],
        reason="Corrección de espacios",
        spaces=[
            {"id": space["id"], "type_id": space["type_id"], "name": "Patio editado", "floor": 1}
        ],
    )
    changed = send(client, "PUT", f"/properties/{pid}", world["owner"], body)
    assert len(changed["spaces"]) == 2 and sum(s["active"] for s in changed["spaces"]) == 1
    send(client, "PUT", f"/properties/{pid}", world["owner"], body, 409)
    sec = world["sectors"][0]
    sector_body = {k: sec[k] for k in ("name", "code", "kind", "parent_id", "active", "boundary")}
    send(
        client,
        "PUT",
        f"/sectors/{sec['id']}",
        world["admin"],
        {**sector_body, "active": False},
        409,
    )
    send(
        client,
        "PUT",
        f"/sectors/{sec['id']}",
        world["admin"],
        {**sector_body, "boundary": polygon(-75.7, -14, 0.0001)},
        409,
    )
    send(
        client,
        "PATCH",
        f"/properties/{pid}/status",
        world["worker"],
        {"version": changed["version"], "status": "archived", "reason": "No permitido"},
        403,
    )
    archived = send(
        client,
        "PATCH",
        f"/properties/{pid}/status",
        world["admin"],
        {"version": changed["version"], "status": "archived", "reason": "Conservación QA"},
    )
    assert archived["status"] == "archived" and len(archived["spaces"]) == 2
    assert send(client, "GET", f"/properties/{pid}/history", world["owner"])
    with Session(test_engine) as db:
        assert (
            len(list(db.scalars(select(PropertySpace).where(PropertySpace.property_id == pid))))
            == 2
        )
        assert all(
            "latitude" not in (event.after or {})
            for event in db.scalars(select(AuditEvent).where(AuditEvent.entity_id == pid))
        )


def test_concurrent_duplicate_and_resolution(client, world):
    body = payload(world, "Concurrencia", lat=-13.994, lng=-75.694)

    def create(h):
        return client.post(
            API + "/properties", headers=world[h], json={**body, "request_id": str(uuid4())}
        )

    with ThreadPoolExecutor(2) as pool:
        responses = list(pool.map(create, ("owner", "neighbor")))
    assert sorted(r.status_code for r in responses) == [201, 409]
    value = next(r.json() for r in responses if r.status_code == 201)
    dup = send(
        client,
        "POST",
        "/properties",
        world["admin"],
        dict(body, request_id=str(uuid4()), duplicate_reason="Coincidencia revisada"),
        201,
    )
    archived = send(
        client,
        "POST",
        f"/properties/{dup['id']}/resolve-duplicate",
        world["admin"],
        {"canonical_id": value["id"], "reason": "Duplicado confirmado", "version": dup["version"]},
    )
    assert archived["status"] == "archived" and archived["duplicate_of_id"] == value["id"]


def test_location_move_revokes_consent_and_worker_write(client, world):
    p = payload(world, "Movimiento", lat=-13.993, lng=-75.693)
    value = send(client, "POST", "/properties", world["owner"], p, 201)
    shared = send(
        client,
        "PATCH",
        f"/properties/{value['id']}/share",
        world["owner"],
        {"version": value["version"], "share_location": True},
    )
    edit = {k: v for k, v in p.items() if k != "request_id"}
    edit.update(
        version=shared["version"],
        reason="Corrección de ubicación",
        latitude=-13.9925,
        longitude=-75.6925,
    )
    edit["spaces"] = [
        {k: s[k] for k in ("id", "type_id", "name", "floor")} for s in shared["spaces"]
    ]
    updated = send(client, "PUT", f"/properties/{value['id']}", world["worker"], edit)
    assert updated["share_location"] is False
    assert updated["updated_at_local"] and updated["timezone"] == "America/Lima"
    edit.update(version=updated["version"], sector_id=world["sectors"][1]["id"], longitude=-75.665)
    send(client, "PUT", f"/properties/{value['id']}", world["worker"], edit, 403)
    send(client, "PUT", f"/properties/{value['id']}", world["owner"], edit, 403)
    moved = send(client, "PUT", f"/properties/{value['id']}", world["admin"], edit)
    assert moved["sector_id"] == world["sectors"][1]["id"]
    send(client, "GET", f"/properties/{value['id']}", world["worker"], status=404)
    events = send(client, "GET", f"/properties/{value['id']}/history", world["owner"])
    assert any(
        e["action"] == "property.updated" and e["role"] == "worker" and e["occurred_at_local"]
        for e in events
    )


def test_overlap_warning_and_demo_seed(client, world, test_engine):
    send(
        client,
        "POST",
        "/sectors",
        world["admin"],
        {
            "name": "Sector de intersección",
            "code": "QA-OVERLAP",
            "boundary": polygon(-75.7, -14, 0.004),
        },
        201,
    )
    p = payload(world, "Advertencia", lat=-13.999, lng=-75.699)
    location = {k: p[k] for k in ("sector_id", "address", "latitude", "longitude")}
    match = send(client, "POST", "/properties/check-location", world["owner"], location)
    assert "Sector de intersección" in match["overlapping_sectors"]
    from app.seed_demo import seed_demo
    from app.territory_models import Property

    with Session(test_engine, expire_on_commit=False) as db:
        seed_demo(db)
        count = len(list(db.scalars(select(Property.id))))
        seed_demo(db)
        assert len(list(db.scalars(select(Property.id)))) == count
