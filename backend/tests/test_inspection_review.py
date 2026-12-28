"""Regression: a complete field inspection renews the preventive evaluation."""

from concurrent.futures import ThreadPoolExecutor

import pytest
from test_phase2 import send
from test_phase2 import world as territory_world
from test_phase3 import point_body, review_body, setup_home
from test_phase4 import assign, command, date_in

world = territory_world


def start(client, world, home):
    worker = world["worker"]
    me = send(client, "GET", "/auth/me", worker)
    visit = assign(client, world, home, me["id"])
    path = "/inspections/" + visit["id"]
    return path, send(client, "POST", path + "/start", worker, command(visit["version"]))


def observe(client, worker, path, visit, points):
    for p in points:
        visit = send(
            client,
            "POST",
            path + "/observations",
            worker,
            command(visit["version"], point_id=p["id"], point_version=p["version"]),
        )
    return visit


def test_complete_inspection_refreshes_inventory_map_and_dashboard(client, world):
    admin, worker, owner = (world[k] for k in ("admin", "worker", "owner"))
    home, types = setup_home(client, world, "Revisión integral", -13.998, -75.698)
    other, other_types = setup_home(client, world, "Pendiente", -13.992, -75.692)
    root = "/properties/" + home["id"]
    sector = home["sector_id"]
    points = [
        send(
            client,
            "POST",
            root + "/points",
            owner,
            point_body(home, types, status="protected", name=f"Tanque {i}"),
            201,
        )
        for i in range(3)
    ]
    for i in range(2):
        send(
            client,
            "POST",
            f"/properties/{other['id']}/points",
            owner,
            point_body(other, other_types, status="protected", name=f"Depósito {i}"),
            201,
        )
    old = send(
        client,
        "POST",
        root + "/reviews",
        owner,
        review_body(home, send(client, "GET", root + "/prevention", owner)),
        201,
    )
    point_path = root + "/points/" + points[0]["id"]
    points[0] = send(
        client,
        "PUT",
        point_path,
        owner,
        {
            **point_body(home, types, status="protected", name="Tanque actualizado"),
            "version": points[0]["version"],
            "action_note": "Actualización del vecino",
        },
    )
    map_path = f"/territory/map?sector_id={sector}"
    dashboard_path = f"/admin/dashboard?sector_id={sector}"
    initial = send(client, "GET", map_path, admin)["sectors"][0]
    assert initial["registered"] == 2 and initial["protected"] == 5
    assert initial["coverage_percent"] == initial["protection_percent"] == 0
    assert send(client, "GET", root, worker)["prevention_status"] == "pending"

    path, visit = start(client, world, home)
    visit = observe(client, worker, path, visit, points)
    body = command(
        visit["version"], status="completed", space_ids=[s["id"] for s in home["spaces"]]
    )
    # A failed close must not persist either the review or the completion.
    send(
        client,
        "POST",
        path + "/finish",
        worker,
        {
            **body,
            "photo": {"content_type": "image/png", "base64_data": "invalid"},
        },
        422,
    )
    assert send(client, "GET", path, worker)["status"] == "in_progress"
    assert len(send(client, "GET", root + "/reviews", worker)) == 1
    with ThreadPoolExecutor(2) as pool:
        closed = list(
            pool.map(lambda _: send(client, "POST", path + "/finish", worker, body), range(2))
        )
    assert all(v["status"] == "completed" and v["id"] == visit["id"] for v in closed)

    for role in (owner, worker, admin):
        state = send(client, "GET", root + "/prevention", role)
        assert state["status"] == "protected" and state["evaluated"] and state["review_current"]
        assert not state["review_changed"] and state["protection_percent"] == 100
        assert send(client, "GET", root, role)["prevention_status"] == "protected"
        assert all(
            p["verification"] == "verified" for p in send(client, "GET", root + "/points", role)
        )
        reviews = send(client, "GET", root + "/reviews", role)
        assert len(reviews) == 2 and reviews[1]["id"] == old["id"]
        assert (
            reviews[0]["role"] == "worker" and reviews[0]["reviewed_at"] == state["last_review_at"]
        )
        assert reviews[0]["counts"]["protected"] == 3
        trail = send(client, "GET", path + "/history", role)
        assert trail[0]["after"]["home_review_id"] == reviews[0]["id"]
        result = send(client, "GET", map_path, role)
        marker = next(m for m in result["markers"] if m.get("id") == home["id"])
        assert marker["prevention_status"] == "protected"
        s = result["sectors"][0]
        assert s["coverage_percent"] == 50 and s["protection_percent"] == 60
    dashboard = send(client, "GET", dashboard_path, admin)["snapshot"]
    assert dashboard["coverage_percent"] == 50 and dashboard["protection_percent"] == 60
    # A new resident change invalidates the current evaluation and point verification again.
    changed = send(
        client,
        "PUT",
        point_path,
        owner,
        {
            **point_body(home, types, status="protected", name="Tanque modificado otra vez"),
            "version": points[0]["version"],
            "action_note": "Nuevo cambio",
        },
    )
    assert changed["verification"] == "pending_reverification"
    state = send(client, "GET", root + "/prevention", worker)
    assert state["status"] == "pending" and state["review_changed"] and not state["evaluated"]
    dashboard = send(client, "GET", dashboard_path, admin)["snapshot"]
    assert dashboard["coverage_percent"] == dashboard["protection_percent"] == 0


@pytest.mark.parametrize(
    "status,lng", [("partial", -75.694), ("closed", -75.696), ("rescheduled", -75.698)]
)
def test_incomplete_visit_does_not_create_review(client, world, status, lng):
    owner, worker = world["owner"], world["worker"]
    home, types = setup_home(client, world, f"Visita {status}", -13.994, lng)
    root = "/properties/" + home["id"]
    point = send(
        client, "POST", root + "/points", owner, point_body(home, types, status="protected"), 201
    )
    path, visit = start(client, world, home)
    if status == "partial":
        visit = observe(client, worker, path, visit, [point])
    body = command(
        visit["version"], status=status, note="Requiere nueva visita", next_date=date_in(4)
    )
    if status == "partial":
        body["space_ids"] = [home["spaces"][0]["id"]]
    assert send(client, "POST", path + "/finish", worker, body)["status"] == status
    assert send(client, "GET", root + "/reviews", worker) == []
    state = send(client, "GET", root + "/prevention", worker)
    assert state["status"] == "pending" and not state["evaluated"]


@pytest.mark.parametrize(
    "point_status,expected,complete,lng",
    [
        ("risk", "risk", True, -75.692),
        ("pending", "pending", False, -75.694),
        (None, "no_points", True, -75.696),
    ],
)
def test_complete_visit_preserves_actual_risk_and_empty_inventory(
    client, world, point_status, expected, complete, lng
):
    owner, worker = world["owner"], world["worker"]
    home, types = setup_home(client, world, f"Estado {expected}", -13.996, lng)
    root = "/properties/" + home["id"]
    path, visit = start(client, world, home)
    if point_status:
        point = send(
            client,
            "POST",
            root + "/points",
            owner,
            point_body(home, types, status=point_status),
            201,
        )
        visit = observe(client, worker, path, visit, [point])
    send(
        client,
        "POST",
        path + "/finish",
        worker,
        command(visit["version"], status="completed", space_ids=[s["id"] for s in home["spaces"]]),
    )
    state = send(client, "GET", root + "/prevention", worker)
    assert state["status"] == expected and state["evaluated"] is complete
    assert state["review_current"] and state["current_protected"] == 0
    assert send(client, "GET", root + "/reviews", worker)[0]["no_points"] is (point_status is None)
