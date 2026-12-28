"""Administrative reporting and audited, authorized exports."""

from base64 import b64encode
from dataclasses import asdict
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Query

from ..audit import record
from ..errors import fail
from ..models import uid, utcnow
from ..report_datasets import dashboard, report, report_state_label
from ..report_documents import pdf, xlsx
from ..report_filters import Filters, options, report_filters
from ..security import Admin, Db
from ..services import commit, institution

router = APIRouter(prefix="/admin", tags=["Indicadores y reportes"])
ReportFilter = Annotated[Filters, Depends(report_filters)]
Kind = Literal["homes", "points", "inspections", "followups", "workers", "campaigns", "cases"]


def check_kind(kind, f):
    if f.worker_id and kind not in ("workers", "inspections", "followups", "campaigns"):
        fail(422, "invalid_filter", "Este reporte no admite filtro por trabajador.")
    if (f.campaign_id or f.round_id) and kind != "campaigns":
        fail(422, "invalid_filter", "Campaña y ronda solo se usan en el reporte de campañas.")
    if f.status and kind == "workers":
        fail(422, "invalid_filter", "El reporte de personal no utiliza un estado único.")


@router.get("/report-options")
def report_options(auth: Admin, db: Db):
    return options(db)


@router.get("/dashboard")
def dashboard_view(auth: Admin, db: Db, filters: ReportFilter):
    if filters.status or filters.campaign_id or filters.round_id:
        fail(
            422,
            "invalid_filter",
            "Usa el reporte específico para filtrar por estado, campaña o ronda.",
        )
    return dashboard(db, auth.user, filters.validate(db))


@router.get("/reports/{kind}")
def preview(
    kind: Kind,
    auth: Admin,
    db: Db,
    filters: ReportFilter,
    offset: int = Query(0, ge=0),
    limit: int = Query(30, ge=1, le=100),
):
    f = filters.validate(db)
    check_kind(kind, f)
    return {**asdict(report(db, auth.user, kind, f, offset, limit)), "filters": f.metadata()}


@router.post("/reports/{kind}/export")
def export(kind: Kind, auth: Admin, db: Db, filters: ReportFilter, format: Literal["pdf", "xlsx"]):
    f = filters.validate(db)
    check_kind(kind, f)
    result = report(db, auth.user, kind, f, 0, None)
    metadata = f.metadata()
    info = {
        "Institución": institution(db).name,
        "Generado": f.local(utcnow()),
        "Responsable": auth.user.name,
        "Sector": metadata["sector"],
        "Trabajador": metadata["worker"],
        "Desde": metadata["date_from"],
        "Hasta": metadata["date_to"],
        "Estado": report_state_label(kind, metadata["status"]),
        "Campaña": metadata["campaign"],
        "Ronda": metadata["round"],
        "Zona horaria": metadata["timezone"],
    }
    content = pdf(result, info) if format == "pdf" else xlsx(result, info)
    # Audit only a generic export event for cases; never record health counts or filters.
    record(
        db,
        auth.user,
        "report.exported",
        "export",
        uid(),
        after={"format": format} if kind == "cases" else {"report": kind, "format": format},
    )
    commit(db)
    return {
        "filename": f"dengue360-{kind}-{f.today.isoformat()}.{format}",
        "mime": "application/pdf"
        if format == "pdf"
        else "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "data": b64encode(content).decode("ascii"),
    }
