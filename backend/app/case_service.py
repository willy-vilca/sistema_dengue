"""Case authorization, immutable history and privacy-preserving metrics."""

from datetime import date

from sqlalchemy import func, select

from .case_models import CaseEvent, CaseReport
from .errors import fail
from .inspection_service import get_task, get_visit, today
from .models import Sector, User, utcnow
from .prevention_service import request_hash, require_replay
from .security import allowed_sector_ids
from .services import institution
from .territory_models import Property
from .territory_service import (
    accessible_properties,
    authorized_property,
    institutional_date,
    lock_territory,
)


def staff(user):
    return user.role in {"admin", "worker"} and user.case_access


def require_staff(user):
    if not staff(user):
        fail(
            403, "case_access_required", "Se requiere autorización específica para acceder a casos."
        )


def query(db, user):
    if user.role != "citizen":
        require_staff(user)
    homes = accessible_properties(db, user).with_only_columns(Property.id)
    return select(CaseReport).where(CaseReport.property_id.in_(homes))


def get_case(db, user, case_id):
    report = db.scalar(query(db, user).where(CaseReport.id == case_id))
    if not report:
        fail(404, "not_found", "No se encontró el reporte.")
    return report


def snapshot(r):
    return {
        "quantity": r.quantity,
        "verified": r.verified,
        "status": r.status,
        "source": r.source,
        "note": r.note,
        "privacy_ack": r.privacy_ack,
        "diagnosis_date": r.diagnosis_date.isoformat(),
        "closed": r.closed,
        "version": r.version,
        "verified_by": r.verified_by,
        "verified_at": r.verified_at.isoformat() if r.verified_at else None,
        "verification_source": r.verification_source,
        "assigned_to": r.assigned_to,
        "due_date": r.due_date.isoformat() if r.due_date else None,
        "inspection_id": r.inspection_id,
        "followup_id": r.followup_id,
    }


def replay(db, user, payload, target):
    fingerprint = request_hash(payload, target)
    event = db.scalar(
        select(CaseEvent).where(
            CaseEvent.actor_id == user.id, CaseEvent.request_id == str(payload.request_id)
        )
    )
    if event:
        require_replay(event, fingerprint)
    return event, fingerprint


def history_event(db, user, report, payload, fingerprint, kind, before=None, reason=""):
    db.add(
        CaseEvent(
            report_id=report.id,
            actor_id=user.id,
            actor_role=user.role,
            request_id=str(payload.request_id),
            request_hash=fingerprint,
            kind=kind,
            before=before,
            after=snapshot(report),
            reason=reason,
        )
    )


def create(db, user, payload):
    if user.role != "citizen":
        require_staff(user)
    elif payload.source != "household":
        fail(403, "source_forbidden", "El ciudadano solo puede declarar información de su hogar.")
    lock_territory(db)
    home = authorized_property(db, user, payload.property_id)
    event, fingerprint = replay(db, user, payload, "create")
    if event:
        return get_case(db, user, event.report_id)
    if home.status != "active":
        fail(409, "inactive_property", "El inmueble no está activo.")
    if payload.diagnosis_date > today(db):
        fail(422, "future_date", "La fecha del diagnóstico comunicado no puede ser futura.")
    duplicate = db.scalar(
        select(CaseReport.id)
        .where(
            CaseReport.property_id == home.id,
            CaseReport.diagnosis_date == payload.diagnosis_date,
            CaseReport.status != "discarded",
        )
        .limit(1)
    )
    if duplicate and not payload.duplicate_ack:
        fail(
            409,
            "possible_case_duplicate",
            "Hay otro reporte de esta vivienda y fecha. Revisa el historial antes de registrar personas distintas.",
        )
    report = CaseReport(
        property_id=home.id,
        diagnosis_date=payload.diagnosis_date,
        quantity=payload.quantity,
        source=payload.source,
        privacy_ack=True,
        note=payload.note,
        created_by=user.id,
    )
    db.add(report)
    db.flush()
    history_event(
        db,
        user,
        report,
        payload,
        fingerprint,
        "created",
        reason="Coincidencia revisada" if duplicate else "",
    )
    return report


def worker_options(db, user, home):
    require_staff(user)
    return [
        {"id": w.id, "name": w.name}
        for w in db.scalars(
            select(User)
            .where(User.role == "worker", User.active.is_(True), User.case_access.is_(True))
            .order_by(User.name)
        )
        if home.sector_id in allowed_sector_ids(db, w) and (user.role == "admin" or user.id == w.id)
    ]


def clear_validation(report):
    report.verified = 0
    report.verified_by = report.verified_at = report.verification_source = None


def change(db, user, case_id, payload):
    require_staff(user)
    lock_territory(db)
    report = get_case(db, user, case_id)
    event, fingerprint = replay(db, user, payload, case_id)
    if event:
        return report
    if report.version != payload.version:
        fail(409, "stale_version", "El reporte cambió. Actualiza su ficha.")
    action = payload.action
    before = snapshot(report)
    if report.status == "discarded" and action not in {"close", "reopen"}:
        fail(
            409,
            "discarded_report",
            "El reporte descartado conserva el historial y no se puede modificar.",
        )
    if (
        action in {"verify", "correct", "discard"}
        and (action == "verify" or report.verified > 0)
        and not user.case_verify
    ):
        fail(
            403, "case_verify_required", "Se requiere permiso específico de verificación sanitaria."
        )
    if action == "review":
        if report.verified:
            fail(
                409,
                "already_verified",
                "Una validación existente requiere una corrección autorizada.",
            )
        report.status = "reviewing"
    elif action == "correct":
        report.quantity = payload.quantity
        clear_validation(report)
        report.status = "reviewing"
    elif action == "verify":
        if payload.verified > report.quantity:
            fail(
                422,
                "invalid_verified_count",
                "La cantidad verificada no puede superar la declarada vigente.",
            )
        report.verified = payload.verified
        report.status = "verified" if report.verified == report.quantity else "partial"
        report.verified_by, report.verified_at = user.id, utcnow()
        report.verification_source = payload.verification_source
    elif action == "discard":
        clear_validation(report)
        report.status = "discarded"
    elif action == "followup":
        home = authorized_property(db, user, report.property_id)
        if payload.assigned_to not in {w["id"] for w in worker_options(db, user, home)}:
            fail(
                422,
                "invalid_case_worker",
                "Selecciona personal autorizado y asignado a la vivienda.",
            )
        if payload.due_date < today(db):
            fail(422, "past_date", "Selecciona una fecha de seguimiento vigente.")
        if payload.inspection_id:
            visit = get_visit(db, user, payload.inspection_id)
            if visit.property_id != home.id:
                fail(422, "invalid_case_link", "La visita debe corresponder a la vivienda.")
        if payload.followup_id:
            task = get_task(db, user, payload.followup_id)
            if task.property_id != home.id or (
                payload.inspection_id and task.inspection_id != payload.inspection_id
            ):
                fail(
                    422,
                    "invalid_case_link",
                    "La acción preventiva debe corresponder a la vivienda y visita.",
                )
        report.assigned_to, report.due_date = payload.assigned_to, payload.due_date
        report.inspection_id, report.followup_id = payload.inspection_id, payload.followup_id
        report.closed = False
    elif action == "close":
        report.closed = True
    elif action == "reopen":
        report.closed = False
    report.version += 1
    history_event(db, user, report, payload, fingerprint, action, before, payload.reason)
    return report


def view(db, report):
    home = db.get(Property, report.property_id)
    zone = institution(db).timezone
    creator = db.get(User, report.created_by)
    assigned = db.get(User, report.assigned_to) if report.assigned_to else None
    verifier = db.get(User, report.verified_by) if report.verified_by else None
    return {
        **snapshot(report),
        "id": report.id,
        "property_id": home.id,
        "property_code": home.code,
        "sector_id": home.sector_id,
        "created_by": creator.name,
        "created_at": institutional_date(report.created_at, zone),
        "verified_by_name": verifier.name if verifier else None,
        "verified_at_local": institutional_date(report.verified_at, zone)
        if report.verified_at
        else None,
        "assigned_name": assigned.name if assigned else None,
    }


def history(db, report, offset, limit):
    zone = institution(db).timezone
    rows = db.execute(
        select(CaseEvent, User.name)
        .join(User, User.id == CaseEvent.actor_id)
        .where(CaseEvent.report_id == report.id)
        .order_by(CaseEvent.occurred_at.desc(), CaseEvent.id)
        .offset(offset)
        .limit(limit)
    )
    return [
        {
            "kind": e.kind,
            "actor": name,
            "role": e.actor_role,
            "occurred_at": institutional_date(e.occurred_at, zone),
            "before": e.before,
            "after": e.after,
            "reason": e.reason,
        }
        for e, name in rows
    ]


def sectors_for(db, user):
    ids = allowed_sector_ids(db, user)
    if user.role == "citizen":
        ids = list(
            db.scalars(
                accessible_properties(db, user)
                .where(Property.status == "active")
                .with_only_columns(Property.sector_id)
                .distinct()
            )
        )
    return list(
        db.scalars(
            select(Sector).where(Sector.id.in_(ids), Sector.active.is_(True)).order_by(Sector.name)
        )
    )


def quarter(db):
    now = today(db)
    start = date(now.year, ((now.month - 1) // 3) * 3 + 1, 1)
    return start, now


def aggregate(db, user, *, date_from=None, date_to=None, sector_id=None):
    if user.role == "worker":
        require_staff(user)
    exact = staff(user)
    # Fixed calendar quarter in all non-privileged views; no alternate filters or
    # complementary totals. Coarse bands reduce disclosure from small changes.
    start, end = quarter(db)
    if exact:
        start, end = date_from or start, date_to or end
    elif date_from is not None or date_to is not None:
        fail(403, "private_filters", "La consulta comunitaria utiliza un período fijo.")
    if start > end or end > today(db):
        fail(422, "invalid_period", "Selecciona un período válido hasta hoy.")
    sectors = [s for s in sectors_for(db, user) if not sector_id or sector_id == s.id]
    metrics = {
        sid: (homes, reported, verified)
        for sid, homes, reported, verified in db.execute(
            select(
                Property.sector_id,
                func.count(func.distinct(CaseReport.property_id)),
                func.sum(CaseReport.quantity),
                func.sum(CaseReport.verified),
            )
            .join(Property, Property.id == CaseReport.property_id)
            .where(
                Property.sector_id.in_([s.id for s in sectors]),
                CaseReport.status != "discarded",
                CaseReport.diagnosis_date.between(start, end),
            )
            .group_by(Property.sector_id)
        )
    }
    threshold = max(5, institution(db).case_threshold)
    results = []
    for sector in sectors:
        homes, reported, verified = metrics.get(sector.id, (0, 0, 0))
        row = {"id": sector.id, "name": sector.name, "boundary": sector.boundary}
        if exact:
            row.update(
                homes=homes,
                reported=reported,
                verified=verified,
                pending=reported - verified,
                suppressed=False,
            )
        elif homes < threshold:
            row.update(suppressed=True)
        else:
            low = max(5, reported // 5 * 5)
            row.update(suppressed=False, reported_band=f"{low}–{low + 4}")
        results.append(row)
    return {
        "sectors": results,
        "period_from": start,
        "period_to": end,
        "threshold": threshold,
        "exact": exact,
        "notice": "Reportes declarados; no cifras oficiales ni diagnóstico.",
    }


def map_data(db, user, sector_id, date_from=None, date_to=None):
    summary = aggregate(db, user, sector_id=sector_id, date_from=date_from, date_to=date_to)
    markers = []
    if staff(user):
        # Only authorized workers/admins: exact home markers for this period.
        rows = db.execute(
            select(Property, func.sum(CaseReport.quantity))
            .join(CaseReport, CaseReport.property_id == Property.id)
            .where(
                Property.sector_id.in_([s["id"] for s in summary["sectors"]]),
                CaseReport.status != "discarded",
                CaseReport.diagnosis_date.between(summary["period_from"], summary["period_to"]),
            )
            .group_by(Property.id)
            .order_by(Property.id)
            .limit(2000)
        )
        markers = [
            {
                "id": p.id,
                "code": p.code,
                "latitude": p.latitude,
                "longitude": p.longitude,
                "kind": "authorized",
                "reported": n,
            }
            for p, n in rows
        ]
    return {**summary, "markers": markers, "layer": "cases"}
