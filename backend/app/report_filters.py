"""Administrative reporting filters and institutional dates."""

from dataclasses import dataclass
from datetime import date, datetime, time, timedelta
from zoneinfo import ZoneInfo

from fastapi import Query
from sqlalchemy import select

from .campaign_models import Campaign, CampaignRound
from .errors import fail
from .models import Sector, User
from .services import institution


@dataclass
class Filters:
    sector_id: str | None = None
    worker_id: str | None = None
    date_from: date | None = None
    date_to: date | None = None
    status: str | None = None
    campaign_id: str | None = None
    round_id: str | None = None

    def validate(self, db):
        self.zone = ZoneInfo(institution(db).timezone)
        self.today = datetime.now(self.zone).date()
        if self.date_from and self.date_to and self.date_from > self.date_to:
            fail(422, "invalid_period", "La fecha inicial debe ser anterior a la final.")
        if self.date_to == date.max:
            fail(422, "invalid_period", "Fecha final fuera de rango.")
        self.sector = db.get(Sector, self.sector_id) if self.sector_id else None
        self.worker = db.get(User, self.worker_id) if self.worker_id else None
        if self.sector_id and not self.sector:
            fail(422, "invalid_sector", "Sector no encontrado.")
        if self.worker_id and not self.worker:
            fail(422, "invalid_worker", "Trabajador no encontrado.")
        self.campaign = db.get(Campaign, self.campaign_id) if self.campaign_id else None
        self.round = db.get(CampaignRound, self.round_id) if self.round_id else None
        if self.campaign_id and not self.campaign:
            fail(422, "invalid_campaign", "Campaña no encontrada.")
        if self.round_id and (
            not self.round or (self.campaign_id and self.round.campaign_id != self.campaign_id)
        ):
            fail(422, "invalid_round", "Ronda no encontrada o no pertenece a la campaña.")
        return self

    def period(self, stmt, col, *, timestamp=False):
        if self.date_from:
            start = (
                datetime.combine(self.date_from, time.min, self.zone)
                if timestamp
                else self.date_from
            )
            stmt = stmt.where(col >= start)
        if self.date_to:
            if timestamp:
                stmt = stmt.where(
                    col < datetime.combine(self.date_to + timedelta(days=1), time.min, self.zone)
                )
            else:
                stmt = stmt.where(col <= self.date_to)
        return stmt

    def sector_filter(self, stmt, col):
        return stmt.where(col == self.sector_id) if self.sector_id else stmt

    def metadata(self):
        return {
            "sector": self.sector.name if self.sector else "Todos",
            "worker": self.worker.name if self.worker else "Todos",
            "date_from": str(self.date_from) if self.date_from else "Sin límite",
            "date_to": str(self.date_to) if self.date_to else "Sin límite",
            "status": self.status or "Todos",
            "campaign": self.campaign.name if self.campaign else "Todas",
            "round": f"{self.round.number}. {self.round.name}" if self.round else "Todas",
            "timezone": str(self.zone),
        }

    def local(self, value):
        return value.astimezone(self.zone).isoformat(timespec="minutes") if value else ""


def report_filters(
    sector_id: str | None = Query(None, max_length=36),
    worker_id: str | None = Query(None, max_length=36),
    date_from: date | None = None,
    date_to: date | None = None,
    status: str | None = Query(None, max_length=30),
    campaign_id: str | None = Query(None, max_length=36),
    round_id: str | None = Query(None, max_length=36),
):
    return Filters(sector_id, worker_id, date_from, date_to, status, campaign_id, round_id)


def options(db):
    campaigns = list(db.scalars(select(Campaign).order_by(Campaign.created_at.desc(), Campaign.id)))
    rounds = {}
    for r in db.scalars(select(CampaignRound).order_by(CampaignRound.number)):
        rounds.setdefault(r.campaign_id, []).append({"id": r.id, "name": f"{r.number}. {r.name}"})
    return {
        "sectors": [
            {"id": s.id, "name": s.name} for s in db.scalars(select(Sector).order_by(Sector.name))
        ],
        "workers": [
            {"id": u.id, "name": u.name}
            for u in db.scalars(select(User).where(User.role == "worker").order_by(User.name))
        ],
        "campaigns": [
            {"id": c.id, "name": c.name, "rounds": rounds.get(c.id, [])} for c in campaigns
        ],
    }
