import os
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session

from app.config import get_settings
from app.db import Base, get_db
from app.main import app
from app.schemas import Registration
from app.services import create_user, seed_defaults

PASSWORD = "Synthetic-Password-123!"


@pytest.fixture(scope="module")
def test_engine():
    """Separate disposable PostgreSQL schema; never truncate or modify public tables."""
    url = os.getenv("TEST_DATABASE_URL", get_settings().database_url)
    schema = "d360test_" + uuid4().hex
    root = create_engine(url)
    with root.begin() as conn:
        conn.execute(text(f'CREATE SCHEMA "{schema}"'))
    engine = create_engine(url, connect_args={"options": f"-csearch_path={schema}"})
    try:
        Base.metadata.create_all(engine)
        with Session(engine, expire_on_commit=False) as db:
            seed_defaults(db)
            create_user(
                db,
                Registration(
                    name="Admin de pruebas",
                    email="admin@example.com",
                    password=PASSWORD,
                ),
                "admin",
                None,
            )
        yield engine
    finally:
        engine.dispose()
        with root.begin() as conn:
            conn.execute(text(f'DROP SCHEMA "{schema}" CASCADE'))
        root.dispose()


@pytest.fixture(scope="module")
def client(test_engine):
    def override():
        with Session(test_engine, expire_on_commit=False) as db:
            yield db

    app.dependency_overrides[get_db] = override
    try:
        with TestClient(app) as c:
            yield c
    finally:
        app.dependency_overrides.clear()
