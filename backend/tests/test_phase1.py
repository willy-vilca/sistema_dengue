import base64
from io import BytesIO

from conftest import PASSWORD
from PIL import Image
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import AuditEvent, LoginSession, User

API = "/api/v1"
ADMIN_EMAIL = "admin@example.com"


def login(client, email, password=PASSWORD, **kwargs):
    response = client.post(
        f"{API}/auth/login",
        json={"email": email, "password": password, "client": "mobile"},
        **kwargs,
    )
    assert response.status_code == 200, response.text
    return {"Authorization": "Bearer " + response.json()["token"]}


def signup(client, email):
    response = client.post(
        f"{API}/auth/register",
        json={
            "name": "Ciudadano de prueba",
            "email": email,
            "password": PASSWORD,
            "phone": "999999999",
        },
    )
    assert response.status_code == 201, response.text
    return response.json()


def create_worker(client, admin, email):
    r = client.post(
        f"{API}/admin/users",
        headers=admin,
        json={
            "name": "Trabajador de prueba",
            "email": email,
            "password": PASSWORD,
            "role": "worker",
        },
    )
    assert r.status_code == 201, r.text
    user = r.json()
    worker = login(client, email)
    assert client.get(f"{API}/sectors", headers=worker).status_code == 403
    assert (
        client.post(
            f"{API}/auth/password",
            headers=worker,
            json={"current_password": PASSWORD, "new_password": PASSWORD + "x"},
        ).status_code
        == 204
    )
    return user, worker


def test_registration_login_and_escalation(client, test_engine):
    email = "citizen@example.com"
    user = signup(client, email)
    assert user["role"] == "citizen"
    assert "password_hash" not in user
    r = client.post(
        f"{API}/auth/register",
        json={
            "name": "Fake admin",
            "email": "bad@example.com",
            "password": PASSWORD,
            "role": "admin",
        },
    )
    assert r.status_code == 422 and PASSWORD not in r.text
    r = client.post(
        f"{API}/auth/register",
        json={"name": "Duplicado", "email": email.upper(), "password": PASSWORD},
    )
    assert r.status_code == 409
    assert (
        client.post(
            f"{API}/auth/login",
            json={"email": email, "password": "incorrecta", "client": "mobile"},
        ).status_code
        == 401
    )
    headers = login(client, email)
    assert client.get(f"{API}/auth/me", headers=headers).json()["id"] == user["id"]
    assert client.get(f"{API}/admin/users", headers=headers).status_code == 403
    assert (
        client.post(
            f"{API}/admin/users",
            headers=headers,
            json={
                "name": "Fake",
                "email": "fake@example.com",
                "password": PASSWORD,
                "role": "admin",
            },
        ).status_code
        == 403
    )
    with Session(test_engine) as db:
        saved = db.get(User, user["id"])
        assert saved.password_hash.startswith("$argon2")
        assert saved.password_hash != PASSWORD
        assert (
            db.scalar(select(LoginSession).where(LoginSession.user_id == user["id"])).token_hash
            != headers["Authorization"][7:]
        )
    assert client.post(f"{API}/auth/logout", headers=headers).status_code == 204
    assert client.get(f"{API}/auth/me", headers=headers).status_code == 401


def test_admin_worker_assignments_and_reset(client):
    admin = login(client, ADMIN_EMAIL)
    worker, worker_headers = create_worker(client, admin, "worker@example.com")
    sector_ids = []
    for i in range(2):
        r = client.post(
            f"{API}/sectors",
            headers=admin,
            json={"name": f"Sector ficticio {i}", "code": f"TEST-{i}"},
        )
        assert r.status_code == 201, r.text
        sector_ids.append(r.json()["id"])
    assert (
        client.put(
            f"{API}/admin/users/{worker['id']}/sectors",
            headers=admin,
            json={"sector_ids": [sector_ids[0]]},
        ).status_code
        == 200
    )
    assert [
        x["id"] for x in client.get(f"{API}/sectors", headers=worker_headers).json()
    ] == sector_ids[:1]
    assert client.get(f"{API}/sectors/{sector_ids[1]}", headers=worker_headers).status_code == 403
    assert (
        client.put(
            f"{API}/sectors/{sector_ids[0]}",
            headers=worker_headers,
            json={"name": "No", "code": "NO"},
        ).status_code
        == 403
    )
    assert (
        client.put(
            f"{API}/admin/users/{worker['id']}/sectors",
            headers=admin,
            json={"sector_ids": ["unknown"]},
        ).status_code
        == 422
    )
    assert (
        client.post(
            f"{API}/admin/users/{worker['id']}/reset-password",
            headers=admin,
            json={"temporary_password": PASSWORD, "reason": "Recuperación de prueba"},
        ).status_code
        == 204
    )
    assert client.get(f"{API}/auth/me", headers=worker_headers).status_code == 401
    new_headers = login(client, "worker@example.com")
    assert client.get(f"{API}/auth/me", headers=new_headers).json()["must_change_password"]
    update = {k: worker[k] for k in ("name", "email", "phone", "role", "case_access")}
    update.update(active=False, reason="Desactivación de prueba")
    assert (
        client.patch(f"{API}/admin/users/{worker['id']}", headers=admin, json=update).status_code
        == 200
    )
    assert client.get(f"{API}/auth/me", headers=new_headers).status_code == 401


def test_institution_catalog_logo_audit(client, test_engine):
    admin = login(client, ADMIN_EMAIL)
    current = client.get(f"{API}/institution", headers=admin).json()
    del current["has_logo"]
    current.update(
        name="Institución ficticia",
        locality="Localidad de prueba",
        map_zoom=12,
        review_days=14,
    )
    assert client.put(f"{API}/institution", headers=admin, json=current).status_code == 200
    assert client.get(f"{API}/institution/public").json()["name"] == current["name"]
    bad = dict(current, map_lat=99)
    assert client.put(f"{API}/institution", headers=admin, json=bad).status_code == 422
    r = client.post(
        f"{API}/catalogs",
        headers=admin,
        json={
            "category": "space_type",
            "code": "test_room",
            "label": "Espacio ficticio",
            "description": "Ejemplo",
            "active": True,
            "sort_order": 10,
        },
    )
    assert r.status_code == 201, r.text
    item = r.json()
    assert (
        client.patch(
            f"{API}/catalogs/{item['id']}",
            headers=admin,
            json={
                "label": item["label"],
                "description": "",
                "active": False,
                "sort_order": 10,
            },
        ).status_code
        == 200
    )
    assert item["id"] not in [x["id"] for x in client.get(f"{API}/catalogs", headers=admin).json()]
    assert item["id"] in [
        x["id"] for x in client.get(f"{API}/catalogs?include_inactive=true", headers=admin).json()
    ]
    buffer = BytesIO()
    Image.new("RGB", (4, 4), "green").save(buffer, format="PNG")
    png = base64.b64encode(buffer.getvalue()).decode()
    assert (
        client.put(
            f"{API}/institution/logo",
            headers=admin,
            json={"content_type": "image/png", "base64_data": png},
        ).status_code
        == 204
    )
    assert client.get(f"{API}/institution/logo").headers["content-type"].startswith("image/png")
    assert client.delete(f"{API}/institution/logo", headers=admin).status_code == 204
    assert (
        client.put(
            f"{API}/institution/logo",
            headers=admin,
            json={
                "content_type": "image/png",
                "base64_data": base64.b64encode(b"<script>alert(1)</script>").decode(),
            },
        ).status_code
        == 422
    )
    assert (
        client.put(
            f"{API}/institution/logo",
            headers=admin,
            json={
                "content_type": "image/png",
                "base64_data": base64.b64encode(buffer.getvalue()[:24]).decode(),
            },
        ).status_code
        == 422
    )
    events = client.get(f"{API}/admin/audit", headers=admin).json()
    assert all(e["occurred_at_local"] and e["timezone"] == current["timezone"] for e in events)
    assert {
        "institution.updated",
        "catalog.created",
        "catalog.updated",
        "institution.logo_updated",
    }.issubset({e["action"] for e in events})
    assert client.delete(f"{API}/admin/audit/{events[0]['id']}", headers=admin).status_code in (
        404,
        405,
    )
    assert PASSWORD not in str(events)
    with Session(test_engine) as db:
        assert db.scalar(
            select(AuditEvent).where(AuditEvent.action == "institution.updated")
        ).actor_id


def test_web_cookie_csrf_and_role(client):
    signup(client, "webcitizen@example.com")
    origin = {"Origin": "http://localhost:8080", "X-Dengue360-Client": "web"}
    r = client.post(
        f"{API}/auth/login",
        headers=origin,
        json={"email": "webcitizen@example.com", "password": PASSWORD, "client": "web"},
    )
    assert r.status_code == 403
    r = client.post(
        f"{API}/auth/login",
        headers=origin,
        json={"email": ADMIN_EMAIL, "password": PASSWORD, "client": "web"},
    )
    assert r.status_code == 200, r.text
    assert "token" not in r.json() and "httponly" in r.headers["set-cookie"].lower()
    assert client.get(f"{API}/auth/me").status_code == 200
    assert (
        client.post(f"{API}/auth/logout", headers={"Origin": "https://evil.example"}).status_code
        == 403
    )
    assert client.post(f"{API}/auth/logout", headers=origin).status_code == 204
    assert client.get(f"{API}/auth/me").status_code == 401


def test_expiry_and_self_lockout(client, test_engine):
    from datetime import timedelta

    from app.models import utcnow
    from app.security import token_digest

    headers = login(client, ADMIN_EMAIL)
    me = client.get(f"{API}/auth/me", headers=headers).json()
    payload = {k: me[k] for k in ("name", "email", "phone", "role", "case_access")}
    payload.update(active=False, reason="Prueba de bloqueo")
    assert (
        client.patch(f"{API}/admin/users/{me['id']}", headers=headers, json=payload).status_code
        == 409
    )
    with Session(test_engine) as db:
        session = db.scalar(
            select(LoginSession).where(
                LoginSession.token_hash == token_digest(headers["Authorization"][7:])
            )
        )
        session.expires_at = utcnow() - timedelta(seconds=1)
        db.commit()
    assert client.get(f"{API}/auth/me", headers=headers).status_code == 401


def test_duplicate_concurrent_and_sector_cycles(client):
    from concurrent.futures import ThreadPoolExecutor

    def submit(_):
        return client.post(
            f"{API}/auth/register",
            json={
                "name": "Concurrente",
                "email": "concurrent@example.com",
                "password": PASSWORD,
            },
        ).status_code

    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(submit, range(2))) == [201, 409]
    admin = login(client, ADMIN_EMAIL)
    parent = client.post(
        f"{API}/sectors", headers=admin, json={"name": "Padre", "code": "PARENT"}
    ).json()
    child = client.post(
        f"{API}/sectors",
        headers=admin,
        json={"name": "Hijo", "code": "CHILD", "parent_id": parent["id"]},
    ).json()
    assert (
        client.put(
            f"{API}/sectors/{parent['id']}",
            headers=admin,
            json={"name": "Padre", "code": "PARENT", "parent_id": child["id"]},
        ).status_code
        == 422
    )
    assert client.get(f"{API}/sectors/{parent['id']}", headers=admin).json()["parent_id"] is None


def test_second_admin_and_role_change_revoke(client):
    admin = login(client, ADMIN_EMAIL)
    created = client.post(
        f"{API}/admin/users",
        headers=admin,
        json={
            "name": "Admin adicional",
            "email": "admin2@example.com",
            "password": PASSWORD,
            "role": "admin",
        },
    )
    assert created.status_code == 201
    secondary = login(client, "admin2@example.com")
    assert client.get(f"{API}/admin/summary", headers=secondary).status_code == 403
    assert (
        client.post(
            f"{API}/auth/password",
            headers=secondary,
            json={"current_password": PASSWORD, "new_password": PASSWORD + "x"},
        ).status_code
        == 204
    )
    assert client.get(f"{API}/admin/summary", headers=secondary).status_code == 200
    user = created.json()
    edit = {k: user[k] for k in ("name", "email", "phone", "active", "case_access")}
    edit.update(role="worker", reason="Cambio de rol de prueba")
    assert (
        client.patch(f"{API}/admin/users/{user['id']}", headers=admin, json=edit).status_code == 200
    )
    assert client.get(f"{API}/auth/me", headers=secondary).status_code == 401
