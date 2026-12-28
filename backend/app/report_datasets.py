"""Reusable report datasets. No notes, photographs, patient or resident identifiers."""

from collections import Counter, defaultdict
from dataclasses import dataclass

from sqlalchemy import Integer, cast, func, or_, select
from sqlalchemy.orm import load_only

from .campaign_models import (
    Campaign,
    CampaignAssignment,
    CampaignEvent,
    CampaignRound,
    CampaignTarget,
    CampaignTask,
)
from .case_models import CaseReport
from .errors import fail
from .inspection_models import FollowUp, Inspection, InspectionEvent, InspectionResult
from .models import CatalogItem, Sector, User, WorkerSector
from .prevention_metrics import aggregate, percentage, summaries
from .prevention_models import HomeReview, PointRevision, WaterPoint
from .services import institution
from .territory_models import Property, PropertySpace

MAX_EXPORT = 3000
LABELS = {
    "active": "Activo",
    "inactive": "Inactivo",
    "archived": "Archivado",
    "pending": "Pendiente",
    "risk": "En riesgo",
    "protected": "Protegido",
    "eliminated": "Eliminado",
    "not_evaluated": "Sin evaluar",
    "no_points": "Sin puntos",
    "scheduled": "Programada",
    "in_progress": "En ejecución",
    "completed": "Finalizada",
    "partial": "Parcial",
    "closed": "Cerrada",
    "uninhabited": "Deshabitada",
    "denied": "Sin ingreso",
    "rescheduled": "Reprogramada",
    "done": "Atendida",
    "verified": "Verificada",
    "reopened": "Reabierta",
    "performed": "Realizada",
    "not_performed": "No realizada",
    "draft": "Borrador",
    "cancelled": "Cancelada",
    "reported": "Declarado",
    "reviewing": "En revisión",
    "discarded": "Descartado",
    "citizen": "Ciudadano",
    "worker": "Trabajador",
    "admin": "Administrador",
    "household": "Hogar",
    "health_professional": "Profesional de salud",
    "authorized_record": "Registro autorizado",
}


def label(value):
    return LABELS.get(value, "Estado no reconocido" if value else "")


# Identical vocabulary to the application's domain-specific status filters.
def report_state_label(kind, value):
    if not value or value == "Todos":
        return "Todos"
    variants = {
        "points": {"pending": "Pendiente de evaluar"},
        "inspections": {
            "completed": "Realizada",
            "in_progress": "En curso",
            "closed": "Vivienda cerrada",
            "denied": "Ingreso no autorizado",
        },
        "followups": {"done": "Realizado", "verified": "Verificado", "reopened": "Reabierto"},
        "campaigns": {
            "partial": "Visita sin completar",
            "closed": "Vivienda cerrada",
            "denied": "Ingreso no autorizado",
            "removed": "Retirada del padrón",
            "outside": "Fuera de campaña",
        },
        "cases": {
            "reported": "Reportado · pendiente de revisión",
            "partial": "Verificado parcialmente",
            "verified": "Verificado totalmente",
        },
        "prevention": {
            "pending": "Revisión pendiente",
            "protected": "Protección declarada vigente",
            "risk": "Riesgo declarado",
            "no_points": "Sin puntos identificados",
        },
    }
    return variants.get(kind, {}).get(value, label(value))


@dataclass
class Dataset:
    title: str
    basis: str
    columns: list[str]
    rows: list[list]
    total: int
    totals: dict


def page(db, stmt, offset, limit):
    count = db.scalar(select(func.count()).select_from(stmt.order_by(None).subquery()))
    if limit is None and count > MAX_EXPORT:
        fail(
            422,
            "report_too_large",
            "El reporte supera 3000 filas. Reduce los filtros para exportarlo.",
        )
    return list(db.execute(stmt.offset(offset).limit(limit))), count


def status_filter(stmt, col, f):
    return stmt.where(col == f.status) if f.status else stmt


def properties_query(f):
    return f.sector_filter(select(Property), Property.sector_id)


def snapshot(db, f):
    props = list(db.scalars(properties_query(f)))
    states = summaries(db, props, institution(db).review_days)
    return props, states


def inspections_query(f):
    stmt = f.sector_filter(select(Inspection), Inspection.sector_id)
    stmt = f.period(stmt, Inspection.schedule_date)
    if f.worker_id:
        stmt = stmt.where(
            or_(Inspection.worker_id == f.worker_id, Inspection.finished_by == f.worker_id)
        )
    return status_filter(stmt, Inspection.status, f)


def followups_query(f):
    stmt = f.sector_filter(
        select(FollowUp).join(Inspection, Inspection.id == FollowUp.inspection_id),
        Inspection.sector_id,
    )
    if f.worker_id:
        stmt = stmt.where(FollowUp.worker_id == f.worker_id)
    return status_filter(f.period(stmt, FollowUp.due_date), FollowUp.status, f)


def tasks_query(f):
    stmt = (
        select(CampaignTask, CampaignRound, CampaignTarget, Campaign)
        .join(CampaignRound, CampaignRound.id == CampaignTask.round_id)
        .join(CampaignTarget, CampaignTarget.id == CampaignTask.target_id)
        .join(Campaign, Campaign.id == CampaignRound.campaign_id)
        .where(CampaignTarget.active.is_(True))
    )
    stmt = f.period(f.sector_filter(stmt, CampaignTarget.sector_id), CampaignRound.schedule_date)
    if f.worker_id:
        stmt = stmt.where(
            or_(
                CampaignTask.executor_id == f.worker_id,
                CampaignTask.id.in_(
                    select(CampaignAssignment.task_id).where(
                        CampaignAssignment.worker_id == f.worker_id
                    )
                ),
            )
        )
    if f.campaign_id:
        stmt = stmt.where(Campaign.id == f.campaign_id)
    if f.round_id:
        stmt = stmt.where(CampaignRound.id == f.round_id)
    return status_filter(stmt, CampaignTask.status, f)


def cases_query(f):
    stmt = (
        select(CaseReport, Property.sector_id)
        .join(Property, Property.id == CaseReport.property_id)
        .where(CaseReport.status != "discarded")
    )
    return status_filter(
        f.period(f.sector_filter(stmt, Property.sector_id), CaseReport.diagnosis_date),
        CaseReport.status,
        f,
    )


def case_totals(db, f):
    base = cases_query(f).subquery()
    homes, reported, verified = db.execute(
        select(
            func.count(func.distinct(base.c.property_id)),
            func.coalesce(func.sum(base.c.quantity), 0),
            func.coalesce(func.sum(base.c.verified), 0),
        )
    ).one()
    return {
        "Viviendas": homes,
        "Declarados": reported,
        "Verificados": verified,
        "Pendientes": reported - verified,
    }


def case_dataset(db, f, offset, limit):
    base = cases_query(f).subquery()
    stmt = (
        select(
            Sector.name,
            base.c.source,
            base.c.status,
            func.count(func.distinct(base.c.property_id)),
            func.sum(base.c.quantity),
            func.sum(base.c.verified),
        )
        .join_from(base, Sector, Sector.id == base.c.sector_id)
        .group_by(Sector.id, Sector.name, base.c.source, base.c.status)
        .order_by(Sector.name, Sector.id, base.c.source, base.c.status)
    )
    results, count = page(db, stmt, offset, limit)
    rows = [
        [s, label(src), report_state_label("cases", st), h, q, v, q - v]
        for s, src, st, h, q, v in results
    ]
    return Dataset(
        "Casos de dengue",
        "Fecha de diagnóstico; no descartados. Viviendas distintas en total (no sumar grupos). Reportes declarados, no cifras oficiales.",
        ["Sector", "Fuente", "Estado", "Viviendas", "Declarados", "Verificados", "Pendientes"],
        rows,
        count,
        case_totals(db, f),
    )


def worker_activity(db, f):
    """Actual dates/actors for work done, scheduled dates for workload."""
    metrics = defaultdict(Counter)
    assignments = defaultdict(list)
    for wid, name in db.execute(
        select(WorkerSector.worker_id, Sector.name)
        .join(Sector, Sector.id == WorkerSector.sector_id)
        .where(*([WorkerSector.sector_id == f.sector_id] if f.sector_id else []))
    ):
        assignments[wid].append(name)

    def grouped(stmt, key, col):
        for actor, count in db.execute(stmt.with_only_columns(col, func.count()).group_by(col)):
            if actor:
                metrics[actor][key] += count

    visits = inspections_query(f)
    grouped(visits, "assigned", Inspection.worker_id)
    finished = f.period(
        f.sector_filter(
            select(Inspection).where(Inspection.finished_at.is_not(None)), Inspection.sector_id
        ),
        Inspection.finished_at,
        timestamp=True,
    )
    grouped(
        finished.where(Inspection.status.in_(("completed", "partial"))),
        "visits",
        Inspection.finished_by,
    )
    grouped(
        finished.where(Inspection.status.in_(("closed", "denied", "uninhabited", "rescheduled"))),
        "incidents",
        Inspection.finished_by,
    )
    results = select(InspectionResult).join(
        Inspection, Inspection.id == InspectionResult.inspection_id
    )
    grouped(
        f.period(
            f.sector_filter(results, Inspection.sector_id),
            InspectionResult.occurred_at,
            timestamp=True,
        ),
        "results",
        InspectionResult.actor_id,
    )
    points = (
        select(PointRevision)
        .join(WaterPoint, WaterPoint.id == PointRevision.point_id)
        .join(Property, Property.id == WaterPoint.property_id)
        .where(PointRevision.actor_role == "worker")
    )
    grouped(
        f.period(
            f.sector_filter(points, Property.sector_id), PointRevision.occurred_at, timestamp=True
        ),
        "actions",
        PointRevision.actor_id,
    )
    reviews = (
        select(HomeReview)
        .join(Property, Property.id == HomeReview.property_id)
        .where(HomeReview.actor_role == "worker")
    )
    grouped(
        f.period(
            f.sector_filter(reviews, Property.sector_id), HomeReview.reviewed_at, timestamp=True
        ),
        "reviews",
        HomeReview.actor_id,
    )
    tasks = followups_query(f).where(FollowUp.status.in_(("pending", "done", "reopened")))
    grouped(tasks, "pending", FollowUp.worker_id)
    events = (
        select(InspectionEvent)
        .join(Inspection, Inspection.id == InspectionEvent.inspection_id)
        .where(InspectionEvent.followup_id.is_not(None), InspectionEvent.actor_role == "worker")
    )
    grouped(
        f.period(
            f.sector_filter(events, Inspection.sector_id),
            InspectionEvent.occurred_at,
            timestamp=True,
        ),
        "followup_actions",
        InspectionEvent.actor_id,
    )
    executed = (
        select(CampaignTask)
        .join(CampaignTarget, CampaignTarget.id == CampaignTask.target_id)
        .where(CampaignTarget.active.is_(True), CampaignTask.status == "performed")
    )
    grouped(
        f.period(
            f.sector_filter(executed, CampaignTarget.sector_id),
            CampaignTask.executed_at,
            timestamp=True,
        ),
        "fumigations",
        CampaignTask.executor_id,
    )
    events = (
        select(CampaignEvent)
        .join(CampaignTask, CampaignTask.id == CampaignEvent.task_id)
        .join(CampaignTarget, CampaignTarget.id == CampaignTask.target_id)
        .where(CampaignEvent.kind == "result", CampaignEvent.actor_role == "worker")
    )
    # Count recorded non-performed attempts, not assignment or rectification events.
    events = events.where(
        CampaignEvent.after["status"]
        .as_string()
        .in_(("closed", "denied", "partial", "not_performed", "rescheduled"))
    )
    grouped(
        f.period(
            f.sector_filter(events, CampaignTarget.sector_id),
            CampaignEvent.occurred_at,
            timestamp=True,
        ),
        "campaign_incidents",
        CampaignEvent.actor_id,
    )
    scheduled = tasks_query(f).with_only_columns(CampaignTask.id).subquery()
    grouped(
        select(CampaignAssignment).where(CampaignAssignment.task_id.in_(select(scheduled.c.id))),
        "campaign_assigned",
        CampaignAssignment.worker_id,
    )
    users = list(
        db.scalars(
            select(User)
            .options(load_only(User.id, User.name, User.active, User.role))
            .where(or_(User.role == "worker", User.id.in_(list(metrics))))
            .order_by(User.name, User.id)
        )
    )
    rows = []
    keys = [
        "assigned",
        "visits",
        "incidents",
        "results",
        "actions",
        "reviews",
        "pending",
        "followup_actions",
        "campaign_assigned",
        "fumigations",
        "campaign_incidents",
    ]
    for u in users:
        if f.worker_id and u.id != f.worker_id:
            continue
        if f.sector_id and not assignments[u.id] and not metrics[u.id]:
            continue
        if u.role != "worker" and not metrics[u.id]:
            continue
        rows.append(
            [
                u.name,
                label(u.role),
                "Activo" if u.active else "Inactivo",
                ", ".join(sorted(assignments[u.id])) or "—",
                *[metrics[u.id][k] for k in keys],
            ]
        )
    return rows


def report(db, user, kind, f, offset=0, limit=30):
    if kind not in ("homes", "points", "inspections", "followups", "workers", "campaigns", "cases"):
        fail(404, "unknown_report", "Reporte no encontrado.")
    if kind == "cases":
        if not user.case_access:
            fail(403, "case_permission", "Se requiere autorización para reportes de casos.")
        return case_dataset(db, f, offset, limit)
    if kind == "workers":
        rows = worker_activity(db, f)
        if limit is None and len(rows) > MAX_EXPORT:
            fail(422, "report_too_large", "Reduce los filtros para exportar.")
        return Dataset(
            "Supervisión de personal",
            "Asignaciones y pendientes por fecha prevista; acciones y resultados por fecha efectiva y actor. Los cambios de puntos y revisiones usan el sector actual del inmueble; visitas y campañas conservan el sector asignado. No hay rastreo GPS.",
            [
                "Persona",
                "Rol",
                "Cuenta",
                "Sectores asignados",
                "Visitas asignadas",
                "Visitas observadas",
                "Incidencias visita",
                "Observaciones",
                "Cambios de puntos",
                "Revisiones",
                "Pendientes",
                "Acciones seguimiento",
                "Tareas campaña",
                "Fumigaciones vigentes",
                "Incidencias campaña",
            ],
            rows[offset : offset + limit] if limit else rows[offset:],
            len(rows),
            {"Personas": len(rows)},
        )
    if kind == "homes":
        stmt = status_filter(
            f.period(properties_query(f), Property.created_at, timestamp=True), Property.status, f
        )
        stmt = (
            stmt.add_columns(Sector.name)
            .join(Sector, Sector.id == Property.sector_id)
            .order_by(Sector.name, Property.code)
        )
        results, count = page(db, stmt, offset, limit)
        states = summaries(db, [p for p, _ in results], institution(db).review_days)
        rows = [
            [
                p.code,
                s,
                label(p.status),
                p.floors,
                report_state_label("prevention", states[p.id]["status"]),
                states[p.id]["active"],
                states[p.id]["risk"],
                states[p.id]["protected"],
                "Sí" if states[p.id]["review_expired"] else "No",
                f.local(p.created_at),
            ]
            for p, s in results
        ]
        return Dataset(
            "Padrón de viviendas",
            "Fecha de alta; inventario y revisiones en su estado actual.",
            [
                "Código",
                "Sector",
                "Estado",
                "Pisos",
                "Prevención",
                "Puntos activos",
                "En riesgo",
                "Protegidos",
                "Revisión vencida",
                "Alta",
            ],
            rows,
            count,
            {"Viviendas": count},
        )
    if kind == "points":
        stmt = (
            select(
                WaterPoint,
                Property.code,
                Sector.name,
                PropertySpace.name,
                CatalogItem.label,
                User.name,
            )
            .join(Property, Property.id == WaterPoint.property_id)
            .join(Sector, Sector.id == Property.sector_id)
            .join(PropertySpace, PropertySpace.id == WaterPoint.space_id)
            .join(CatalogItem, CatalogItem.id == WaterPoint.type_id)
            .join(User, User.id == WaterPoint.updated_by)
        )
        stmt = status_filter(
            f.period(
                f.sector_filter(stmt, Property.sector_id), WaterPoint.updated_at, timestamp=True
            ),
            WaterPoint.status,
            f,
        )
        results, count = page(
            db, stmt.order_by(Sector.name, Property.code, WaterPoint.id), offset, limit
        )
        rows = [
            [
                code,
                sector,
                space,
                typ,
                p.name,
                report_state_label("points", p.status),
                actor,
                f.local(p.updated_at),
            ]
            for p, code, sector, space, typ, actor in results
        ]
        return Dataset(
            "Inventario de puntos",
            "Última modificación; estado actual, incluye eliminados e inmuebles inactivos si no se filtra.",
            ["Vivienda", "Sector", "Espacio", "Tipo", "Punto", "Estado", "Último actor", "Fecha"],
            rows,
            count,
            {"Puntos": count},
        )
    if kind == "inspections":
        stmt = (
            inspections_query(f)
            .add_columns(Property.code, Sector.name, User.name)
            .join(Property, Property.id == Inspection.property_id)
            .join(Sector, Sector.id == Inspection.sector_id)
            .join(User, User.id == Inspection.worker_id)
        )
        results, count = page(
            db, stmt.order_by(Inspection.schedule_date.desc(), Inspection.id), offset, limit
        )
        actors = {
            u.id: u.name
            for u in db.scalars(
                select(User)
                .options(load_only(User.id, User.name))
                .where(User.id.in_([v.finished_by for v, *_ in results if v.finished_by]))
            )
        }
        rows = [
            [
                code,
                sector,
                str(v.schedule_date),
                report_state_label("inspections", v.status),
                worker,
                actors.get(v.finished_by, ""),
                f.local(v.finished_at),
            ]
            for v, code, sector, worker in results
        ]
        return Dataset(
            "Inspecciones",
            "Fecha programada; incluye resultado actual y actor efectivo.",
            [
                "Vivienda",
                "Sector",
                "Fecha prevista",
                "Estado",
                "Responsable",
                "Actor del cierre",
                "Cierre efectivo",
            ],
            rows,
            count,
            {"Visitas": count},
        )
    if kind == "followups":
        stmt = (
            followups_query(f)
            .add_columns(Property.code, Sector.name, User.name)
            .join(Property, Property.id == FollowUp.property_id)
            .join(Sector, Sector.id == Inspection.sector_id)
            .join(User, User.id == FollowUp.worker_id)
        )
        results, count = page(db, stmt.order_by(FollowUp.due_date, FollowUp.id), offset, limit)
        rows = [
            [
                code,
                sector,
                worker,
                str(v.due_date),
                report_state_label("followups", v.status),
                label(v.responsibility),
                "Sí" if v.due_date < f.today and v.status != "verified" else "No",
            ]
            for v, code, sector, worker in results
        ]
        return Dataset(
            "Correcciones y seguimientos",
            "Fecha de vencimiento; estado y responsabilidad actuales.",
            ["Vivienda", "Sector", "Trabajador", "Vence", "Estado", "Responsabilidad", "Vencida"],
            rows,
            count,
            {"Seguimientos": count},
        )
    stmt = (
        tasks_query(f)
        .add_columns(Property.code, Sector.name)
        .join(Property, Property.id == CampaignTarget.property_id)
        .join(Sector, Sector.id == CampaignTarget.sector_id)
    )
    results, count = page(
        db,
        stmt.order_by(Campaign.name, Campaign.id, CampaignRound.number, Property.code),
        offset,
        limit,
    )
    assignments = defaultdict(list)
    for tid, name in db.execute(
        select(CampaignAssignment.task_id, User.name)
        .join(User, User.id == CampaignAssignment.worker_id)
        .where(CampaignAssignment.task_id.in_([t.id for t, *_ in results]))
        .order_by(User.name)
    ):
        assignments[tid].append(name)
    actors = {
        u.id: u.name
        for u in db.scalars(
            select(User)
            .options(load_only(User.id, User.name))
            .where(User.id.in_([t.executor_id for t, *_ in results if t.executor_id]))
        )
    }
    rows = [
        [
            c.name,
            label(c.status),
            r.number,
            str(r.schedule_date),
            code,
            sector,
            report_state_label("campaigns", t.status),
            ", ".join(assignments[t.id]),
            actors.get(t.executor_id, ""),
            f.local(t.executed_at),
        ]
        for t, r, _, c, code, sector in results
    ]
    base = tasks_query(f).with_only_columns(CampaignTask.status).subquery()
    performed = db.scalar(
        select(func.count()).select_from(base).where(base.c.status == "performed")
    )
    return Dataset(
        "Campañas por ronda",
        "Fecha prevista de la ronda; padrón activo y resultado vigente. Cada fila es una tarea, no una vivienda distinta.",
        [
            "Campaña",
            "Estado campaña",
            "Ronda",
            "Fecha prevista",
            "Vivienda",
            "Sector",
            "Resultado",
            "Responsables",
            "Ejecutor",
            "Ejecución efectiva",
        ],
        rows,
        count,
        {
            "Tareas": count,
            "Realizadas": performed,
            "Sin realizar": count - performed,
            "Avance %": percentage(performed, count),
        },
    )


def dashboard(db, user, f):
    props, states = snapshot(db, f)
    by_sector = defaultdict(list)
    for p in props:
        by_sector[p.sector_id].append(p)
    sectors = list(
        db.scalars(f.sector_filter(select(Sector), Sector.id).order_by(Sector.name, Sector.id))
    )
    visits_base = inspections_query(f).subquery()
    visits = dict(
        db.execute(select(visits_base.c.status, func.count()).group_by(visits_base.c.status)).all()
    )
    task_base = (
        tasks_query(f).with_only_columns(CampaignTask.status, CampaignRound.campaign_id).subquery()
    )
    tasks = dict(
        db.execute(select(task_base.c.status, func.count()).group_by(task_base.c.status)).all()
    )
    campaigns = db.scalar(select(func.count(func.distinct(task_base.c.campaign_id))))
    active_workers = (
        select(func.count()).select_from(User).where(User.role == "worker", User.active.is_(True))
    )
    if f.sector_id:
        active_workers = active_workers.where(
            User.id.in_(select(WorkerSector.worker_id).where(WorkerSector.sector_id == f.sector_id))
        )
    if f.worker_id:
        active_workers = active_workers.where(User.id == f.worker_id)
    review_day = func.date(func.timezone(str(f.zone), HomeReview.reviewed_at))

    def review_count(key):
        return func.coalesce(func.sum(cast(HomeReview.counts[key].as_string(), Integer)), 0)

    reviews = (
        select(
            review_day,
            func.count(),
            func.count(func.distinct(HomeReview.property_id)),
            review_count("protected"),
            review_count("risk"),
            review_count("pending"),
            func.sum(cast(HomeReview.no_points, Integer)),
        )
        .join(Property, Property.id == HomeReview.property_id)
        .where(Property.status == "active")
    )
    reviews = f.period(
        f.sector_filter(reviews, Property.sector_id), HomeReview.reviewed_at, timestamp=True
    )
    if f.worker_id:
        reviews = reviews.where(HomeReview.actor_id == f.worker_id)
    current = aggregate(props, states)
    trend = [
        {
            "date": str(day),
            "reviews": n,
            "homes": homes,
            "protected": protected,
            "risk": risk,
            "pending": pending,
            "no_points": no_points,
            "protection_percent": percentage(protected, protected + risk),
            "risk_percent": percentage(risk, protected + risk),
            "coverage_current_roster": percentage(homes, current["registered"]),
        }
        for day, n, homes, protected, risk, pending, no_points in db.execute(
            reviews.group_by(review_day).order_by(review_day)
        )
    ]
    expiry = Counter()
    for p in props:
        state = states[p.id]
        if p.status == "active" and state["next_review_at"]:
            due = state["next_review_at"].astimezone(f.zone).date()
            if state["review_expired"]:
                expiry[str(due)] += 1
    return {
        "snapshot": current,
        "registered_total": len(props),
        "sectors_active": sum(s.active for s in sectors),
        "workers_active": db.scalar(active_workers),
        "sectors": [
            {"id": s.id, "name": s.name, **aggregate(by_sector[s.id], states)} for s in sectors
        ],
        "visits": visits,
        "tasks": tasks,
        "campaigns": campaigns,
        "cases": case_totals(db, f) if user.case_access else None,
        "trend": trend,
        "expiry": [{"date": day, "homes": n} for day, n in sorted(expiry.items())],
        "filters": f.metadata(),
        "snapshot_basis": "Estado actual de viviendas activas; fecha y trabajador no afectan el inventario.",
        "period_basis": "Visitas por fecha programada; campañas por fecha de ronda; revisiones por fecha efectiva. Casos por diagnóstico sin filtro de trabajador.",
    }
