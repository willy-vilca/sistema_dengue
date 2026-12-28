"""Migration acceptance: legacy consent never expands silently."""

from pathlib import Path
from uuid import uuid4

from alembic import command
from alembic.config import Config
from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url

from app.config import get_settings


def test_community_migrations_preserve_legacy_sharing(monkeypatch):
    url = get_settings().database_url
    schema = "d360_community_migration_" + uuid4().hex
    engine = create_engine(url)
    with engine.begin() as conn:
        conn.execute(text(f'CREATE SCHEMA "{schema}"'))
    target = None
    try:
        with monkeypatch.context() as env:
            env.setenv(
                "DATABASE_URL",
                make_url(url)
                .update_query_dict(
                    {
                        "options": "-csearch_path=" + schema,
                    }
                )
                .render_as_string(hide_password=False),
            )
            get_settings.cache_clear()
            backend = Path(__file__).resolve().parents[1]
            cfg = Config(str(backend / "alembic.ini"))
            cfg.set_main_option("script_location", str(backend / "migrations"))
            command.upgrade(cfg, "5dfbb1ea416f")
            target = create_engine(get_settings().database_url)
            with target.begin() as conn:
                conn.execute(
                    text("""
                    INSERT INTO users(id,name,email,password_hash,role,active,must_change_password,
                    case_access,case_verify,created_at,updated_at)
                    VALUES ('qa','QA','qa@example.test','unused','citizen',true,false,false,false,now(),now())
                """)
                )
                conn.execute(
                    text("""
                    INSERT INTO sectors(id,name,code,kind,active,created_at)
                    VALUES ('sector','Sector QA','QA','Sector',true,now())
                """)
                )
                conn.execute(
                    text("""
                    INSERT INTO catalog_items(id,category,code,label,description,active,sort_order)
                    VALUES ('type','property_type','home','Vivienda','',true,0)
                """)
                )
                conn.execute(
                    text("""
                    INSERT INTO properties(id,code,sector_id,property_type_id,address,address_key,
                    reference,latitude,longitude,location_source,floors,status,version,
                    share_location,share_prevention,primary_citizen_id,request_id,created_by,updated_by,
                    created_at,updated_at)
                    VALUES ('home','INM-QA','sector','type','QA','qa','',-14,-75,'manual',
                    1,'active',1,true,true,'qa','request','qa','qa',now(),now())
                """)
                )
            command.upgrade(cfg, "head")
            command.check(cfg)
            select = text("""
                SELECT share_location,share_prevention,share_campaign,
                share_prevention_details,share_verification FROM properties WHERE id='home'
            """)
            with target.connect() as conn:
                assert conn.execute(select).one() == (True, True, False, False, False)
            command.downgrade(cfg, "5dfbb1ea416f")
            command.upgrade(cfg, "head")
            command.check(cfg)
            with target.connect() as conn:
                assert conn.execute(select).one() == (True, True, False, False, False)
    finally:
        get_settings.cache_clear()
        if target is not None:
            target.dispose()
        with engine.begin() as conn:
            conn.execute(text(f'DROP SCHEMA "{schema}" CASCADE'))
        engine.dispose()
