"""Restricted routes; no case identifiers in shared property or prevention endpoints."""

import csv
import io
from datetime import date

from fastapi import APIRouter, Query
from sqlalchemy import select

from .. import case_service as svc
from ..audit import record
from ..case_models import CaseReport
from ..case_schemas import CaseChange, CaseCreate
from ..errors import fail
from ..models import uid
from ..security import Current, Db
from ..services import commit
from ..territory_models import Property
from ..territory_service import authorized_property

router = APIRouter(tags=["Casos de dengue"])


@router.get("/cases/summary")
def summary(
    auth: Current,
    db: Db,
    sector_id: str | None = None,
    date_from: date | None = None,
    date_to: date | None = None,
):
    return svc.aggregate(db, auth.user, sector_id=sector_id, date_from=date_from, date_to=date_to)


@router.get("/cases/export")
def export(
    auth: Current,
    db: Db,
    sector_id: str | None = None,
    date_from: date | None = None,
    date_to: date | None = None,
):
    svc.require_staff(auth.user)
    data = svc.aggregate(db, auth.user, sector_id=sector_id, date_from=date_from, date_to=date_to)
    stream = io.StringIO()
    writer = csv.writer(stream)
    writer.writerow(
        ["Sector", "Desde", "Hasta", "Viviendas", "Reportados", "Verificados", "Pendientes"]
    )
    for row in data["sectors"]:
        # Neutralize spreadsheet formula injection in configurable sector names.
        name = row["name"]
        if name.lstrip().startswith(("=", "+", "-", "@")) or name.startswith(("\t", "\r", "\n")):
            name = "'" + name
        writer.writerow(
            [
                name,
                data["period_from"],
                data["period_to"],
                row["homes"],
                row["reported"],
                row["verified"],
                row["pending"],
            ]
        )
    record(db, auth.user, "case.aggregate_export", "export", uid())
    commit(db)
    return {"csv": stream.getvalue()}


@router.get("/cases/workers")
def workers(property_id: str, auth: Current, db: Db):
    svc.require_staff(auth.user)
    return svc.worker_options(db, auth.user, authorized_property(db, auth.user, property_id))


@router.get("/cases")
def reports(
    auth: Current,
    db: Db,
    property_id: str | None = None,
    sector_id: str | None = None,
    status: str | None = None,
    date_from: date | None = None,
    date_to: date | None = None,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    query = svc.query(db, auth.user)
    if property_id:
        authorized_property(db, auth.user, property_id)
        query = query.where(CaseReport.property_id == property_id)
    if sector_id:
        query = query.where(
            CaseReport.property_id.in_(select(Property.id).where(Property.sector_id == sector_id))
        )
    if status:
        query = query.where(CaseReport.status == status)
    if date_from and date_to and date_from > date_to:
        fail(422, "invalid_period", "La fecha inicial debe ser anterior a la final.")
    if date_from:
        query = query.where(CaseReport.diagnosis_date >= date_from)
    if date_to:
        query = query.where(CaseReport.diagnosis_date <= date_to)
    return [
        svc.view(db, r)
        for r in db.scalars(
            query.order_by(CaseReport.diagnosis_date.desc(), CaseReport.id)
            .offset(offset)
            .limit(limit)
        )
    ]


@router.post("/cases", status_code=201)
def create(payload: CaseCreate, auth: Current, db: Db):
    report = svc.create(db, auth.user, payload)
    commit(db)
    return svc.view(db, report)


@router.get("/cases/{case_id}")
def detail(case_id: str, auth: Current, db: Db):
    return svc.view(db, svc.get_case(db, auth.user, case_id))


@router.post("/cases/{case_id}/change")
def change(case_id: str, payload: CaseChange, auth: Current, db: Db):
    report = svc.change(db, auth.user, case_id, payload)
    commit(db)
    return svc.view(db, report)


@router.get("/cases/{case_id}/history")
def history(
    case_id: str,
    auth: Current,
    db: Db,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    return svc.history(db, svc.get_case(db, auth.user, case_id), offset, limit)
