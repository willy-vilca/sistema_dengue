"""MC-06/07: public projections must never bypass territorial or medical access."""

from test_phase2 import send
from test_phase2 import world as territory_world
from test_phase3 import point_body, review_body, setup_home
from test_phase4 import assign, command, date_in
from test_phase5 import report_body

world = territory_world


def share(client, auth, home, **choices):
    root = "/properties/" + home["id"]
    fresh = send(client, "GET", root, auth)
    return send(
        client,
        "PATCH",
        root + "/share",
        auth,
        {
            "version": fresh["version"],
            "share_location": True,
            **choices,
        },
    )


def test_campaign_community_rounds_consent_and_scope(client, world):
    admin, owner, neighbor, other, worker = (
        world[k] for k in ("admin", "owner", "neighbor", "outsider", "worker")
    )
    a, b = (s["id"] for s in world["sectors"])
    own, _ = setup_home(client, world, "MC6 propia", -13.998, -75.698)
    shared, _ = setup_home(client, world, "MC6 vecina", -13.997, -75.697, owner="neighbor")
    hidden, _ = setup_home(client, world, "MC6 oculta", -13.996, -75.696, owner="neighbor")
    foreign, _ = setup_home(
        client, world, "MC6 fuera", -13.994, -75.665, owner="outsider", sector=1
    )
    share(client, neighbor, shared, share_campaign=True)
    # Location consent alone is not consent to publish campaign results.
    share(client, neighbor, hidden)
    share(client, other, foreign, share_campaign=True)
    today = date_in(0)
    tomorrow = date_in(1)
    c = send(
        client,
        "POST",
        "/campaigns",
        admin,
        command(
            name="MC6 comunitaria",
            reason="Razón privada",
            notes="Nota privada",
            start_date=today,
            end_date=date_in(4),
            sector_ids=[a, b],
            rounds=[
                {"name": "Primera", "schedule_date": today},
                {"name": "Segunda", "schedule_date": tomorrow},
            ],
        ),
        201,
    )
    path = "/campaigns/" + c["id"]
    public = path + "/community-map"
    send(client, "GET", public, owner, status=404)

    def change(action, **fields):
        nonlocal c
        c = send(client, "POST", path + "/" + action, admin, command(c["version"], **fields))

    change(
        "targets",
        mode="individual",
        property_ids=[h["id"] for h in (own, shared, hidden, foreign)],
        reason="Padrón de prueba",
    )
    w = send(client, "GET", "/auth/me", worker)["id"]
    change("assignments", scope="sector", sector_id=a, worker_ids=[w], reason="Brigada")
    change("transition", status="scheduled")
    change("transition", status="in_progress")
    r1, r2 = [r["id"] for r in c["rounds"]]
    tasks = send(client, "GET", path + "/tasks?round_id=" + r1, admin)
    task = next(t for t in tasks if t["property_id"] == shared["id"])
    send(
        client,
        "POST",
        "/campaign-tasks/" + task["id"] + "/result",
        worker,
        command(task["version"], status="performed"),
    )
    result = send(client, "GET", public + "?round_id=" + r1, owner)
    assert result["progress"] == {"total": 6, "performed": 1, "pending": 5, "percent": 16.7}
    assert result["coverage"]["complete"] == 0
    assert result["rounds"][0]["progress"]["percent"] == 33.3
    assert result["rounds"][1]["progress"]["percent"] == 0
    assert len(result["sectors"]) == 1
    assert result["sectors"][0]["without_marker"]["total"] == 1
    markers = {m["latitude"]: m for m in result["markers"]}
    assert set(markers) == {own["latitude"], shared["latitude"]}
    assert markers[shared["latitude"]]["campaign_status"] == "performed"
    assert all(
        set(m) == {"latitude", "longitude", "campaign_status", "code"} for m in markers.values()
    )
    assert all(
        h["id"] not in str(result)
        and h["address"] not in str(result)
        and h["code"] not in str(result)
        for h in (own, shared, hidden, foreign)
    )
    assert (
        send(client, "GET", public + "?round_id=" + r2, owner)["markers"][0]["campaign_status"]
        == "pending"
    )
    assert all(
        m["campaign_status"] == "pending" for m in send(client, "GET", public, owner)["markers"]
    )
    assert send(client, "GET", public + "?limit=1", owner)["has_more"]
    assert len(send(client, "GET", public + "?limit=1&offset=1", owner)["markers"]) == 1
    send(client, "GET", public + "?sector_id=" + b, owner, status=404)
    send(client, "GET", public + "?round_id=unknown", owner, status=404)
    send(client, "GET", public, admin, status=403)
    send(client, "GET", public, worker, status=403)
    assert len(send(client, "GET", public, other)["markers"]) == 1
    # Operational endpoints remain restricted; no task identity is leaked.
    send(client, "GET", path + "/map?round_id=" + r1, owner, status=403)
    send(client, "GET", "/campaign-tasks/" + task["id"], owner, status=404)
    share(client, neighbor, shared, share_campaign=False)
    revoked = send(client, "GET", public + "?round_id=" + r1, owner)
    assert len(revoked["markers"]) == 1 and revoked["progress"] == result["progress"]
    assert revoked["sectors"][0]["without_marker"]["performed"] == 1


def test_prevention_shared_detail_verification_revocation_and_medical_privacy(client, world):
    owner, neighbor, other, admin, worker = (
        world[k] for k in ("owner", "neighbor", "outsider", "admin", "worker")
    )
    home, types = setup_home(client, world, "MC7 privada", -13.993, -75.693)
    root = "/properties/" + home["id"]
    shared = "/territory/shared-properties/" + home["id"]
    points = [
        send(
            client,
            "POST",
            root + "/points",
            owner,
            point_body(home, types, name=f"Nombre privado {i}", status="protected"),
            201,
        )
        for i in range(12)
    ]
    review = send(client, "GET", root + "/prevention", owner)
    send(client, "POST", root + "/reviews", owner, review_body(home, review), 201)
    report = send(client, "POST", "/cases", owner, report_body(home, 2), 201)
    send(client, "GET", shared, neighbor, status=404)
    send(client, "GET", root, neighbor, status=404)
    share(client, owner, home, share_prevention=True)
    send(client, "GET", shared, neighbor, status=404)

    def marker():
        return next(
            m
            for m in send(client, "GET", "/territory/map", neighbor)["markers"]
            if m["latitude"] == home["latitude"]
        )

    assert "id" not in marker()
    share(client, owner, home, share_prevention=True, share_prevention_details=True)
    assert marker()["id"] == "shared:" + home["id"]
    result = send(client, "GET", shared, neighbor)
    assert result["counts"] == {"active": 12, "protected": 12, "risk": 0, "pending": 0}
    assert result["review_current"] and result["review_date"] and result["review_due"]
    assert (
        len(result["points"]) == 11
        and len(send(client, "GET", shared + "?offset=10", neighbor)["points"]) == 2
    )
    assert all(set(p) == {"type", "space_type", "status"} for p in result["points"])
    assert "Nombre privado" not in str(result) and "Dato ficticio" not in str(result)
    assert all(k not in result for k in ("code", "address", "id", "residents", "latitude", "cases"))
    send(client, "GET", root + "/points", neighbor, status=404)
    send(client, "GET", "/cases/" + report["id"], neighbor, status=404)
    assert send(client, "GET", "/territory/map?layer=cases", neighbor)["markers"] == []
    send(client, "GET", shared, other, status=404)
    send(client, "GET", shared, worker, status=403)
    fresh = send(client, "GET", root, admin)
    send(
        client,
        "PATCH",
        root + "/share",
        admin,
        {"version": fresh["version"], "share_location": True},
        403,
    )

    visit = assign(client, world, home)
    path = "/inspections/" + visit["id"]
    visit = send(client, "POST", path + "/start", worker, command(visit["version"]))
    point = points[0]
    visit = send(
        client,
        "POST",
        path + "/observations",
        worker,
        command(
            visit["version"], point_id=point["id"], point_version=point["version"], note="Privado"
        ),
    )
    send(
        client,
        "POST",
        path + "/finish",
        worker,
        command(visit["version"], status="partial", note="Falta revisión", next_date=date_in(5)),
    )
    share(
        client,
        owner,
        home,
        share_prevention=True,
        share_prevention_details=True,
        share_verification=True,
    )

    def all_points():
        return (
            send(client, "GET", shared, neighbor)["points"][:10]
            + send(client, "GET", shared + "?offset=10", neighbor)["points"]
        )

    view = all_points()
    assert sum(p["verification"] == "verified" for p in view) == 1
    verified = next(p for p in view if p["verification"] == "verified")
    assert verified["observed_status"] == "protected" and verified["observed_date"]
    assert set(verified) == {
        "type",
        "space_type",
        "status",
        "verification",
        "observed_status",
        "observed_date",
    }
    send(
        client,
        "PUT",
        root + "/points/" + point["id"],
        owner,
        {
            **point_body(home, types, name="Cambio privado", status="risk"),
            "version": point["version"],
            "action_note": "Cambio QA",
        },
    )
    assert any(p["verification"] == "pending_reverification" for p in all_points())
    share(client, owner, home, share_prevention=True, share_prevention_details=True)
    assert all("verification" not in p for p in all_points())
    share(client, owner, home, share_prevention=True)
    send(client, "GET", shared, neighbor, status=404)
    assert "id" not in marker()
    revoked = share(
        client,
        owner,
        home,
        share_location=False,
        share_campaign=True,
        share_prevention=True,
        share_prevention_details=True,
        share_verification=True,
    )
    assert all(
        revoked[key] is False
        for key in (
            "share_location",
            "share_campaign",
            "share_prevention",
            "share_prevention_details",
            "share_verification",
        )
    )
    assert all(
        m["latitude"] != home["latitude"]
        for m in send(client, "GET", "/territory/map", neighbor)["markers"]
    )
    send(client, "GET", shared, neighbor, status=404)

    # Archiving and reactivating cannot silently restore permissions.
    shared_again = share(
        client,
        owner,
        home,
        share_prevention=True,
        share_prevention_details=True,
        share_verification=True,
        share_campaign=True,
    )
    archived = send(
        client,
        "PATCH",
        root + "/status",
        admin,
        {
            "version": shared_again["version"],
            "status": "archived",
            "reason": "QA archivo",
        },
    )
    assert not any(
        archived[k]
        for k in (
            "share_location",
            "share_prevention",
            "share_prevention_details",
            "share_verification",
            "share_campaign",
        )
    )
    send(client, "GET", shared, neighbor, status=404)
    restored = send(
        client,
        "PATCH",
        root + "/status",
        admin,
        {
            "version": archived["version"],
            "status": "active",
            "reason": "QA restauración",
        },
    )
    assert restored["share_location"] is False and restored["share_prevention_details"] is False
    send(client, "GET", shared, neighbor, status=404)
