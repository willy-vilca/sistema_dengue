"""Citizen campaign projection: frozen roster counts and explicitly consented pins."""

from collections import defaultdict

from sqlalchemy import select

from .campaign_access import campaign_sectors, rounds_for
from .campaign_models import CampaignRound, CampaignTarget, CampaignTask
from .campaign_views import counts, round_view
from .errors import fail
from .models import Sector, User
from .territory_models import HouseholdLink, Property
from .territory_service import accessible_properties, community_sector_ids


def community_map(db, user, campaign, round_id, sector_id, offset, limit):
    if user.role != "citizen":
        fail(403, "forbidden", "Vista reservada a vecinos.")
    sectors = community_sector_ids(db, user).intersection(campaign_sectors(db, campaign))
    if sector_id is not None and sector_id not in sectors:
        fail(404, "not_found", "No se encontró el sector de la campaña.")
    rounds = rounds_for(db, campaign)
    if round_id is not None and round_id not in {r.id for r in rounds}:
        fail(404, "not_found", "No se encontró la ronda.")
    selected = {sector_id} if sector_id else sectors
    # Counts use frozen targets; marker disclosure additionally requires current location.
    rows = db.execute(
        select(CampaignTask, CampaignTarget, CampaignRound, Property)
        .join(CampaignTarget, CampaignTarget.id == CampaignTask.target_id)
        .join(CampaignRound, CampaignRound.id == CampaignTask.round_id)
        .join(Property, Property.id == CampaignTarget.property_id)
        .where(
            CampaignTarget.campaign_id == campaign.id,
            CampaignTarget.active.is_(True),
            CampaignTarget.sector_id.in_(selected),
        )
        .order_by(CampaignRound.number, CampaignTarget.id)
    ).all()
    grouped = defaultdict(list)
    for row in rows:
        grouped[row[1].id].append(row)
    complete = sum(all(t.status == "performed" for t, *_ in group) for group in grouped.values())
    owned = set(db.scalars(accessible_properties(db, user).with_only_columns(Property.id)))
    consent_homes = set(
        db.scalars(
            select(Property.id)
            .join(User, User.id == Property.primary_citizen_id)
            .join(
                HouseholdLink,
                (HouseholdLink.property_id == Property.id) & (HouseholdLink.citizen_id == User.id),
            )
            .where(
                User.active.is_(True),
                User.role == "citizen",
                HouseholdLink.status == "approved",
                Property.share_location.is_(True),
                Property.share_campaign.is_(True),
                Property.sector_id.in_(selected),
                Property.status == "active",
            )
        )
    )
    selected_rows = [row for row in rows if round_id is None or row[2].id == round_id]
    # Without a round, a pin indicates fulfillment of all rounds for this home.
    marker_groups = defaultdict(list)
    for row in selected_rows:
        marker_groups[row[1].id].append(row)
    pins = []
    hidden = defaultdict(list)
    for group in marker_groups.values():
        _, target, _, home = group[0]
        authorized = home.id in owned or home.id in consent_homes
        unchanged = (
            home.status == "active"
            and home.sector_id == target.sector_id
            and home.latitude == target.latitude
            and home.longitude == target.longitude
        )
        if authorized and unchanged:
            performed = all(task.status == "performed" for task, *_ in group)
            pins.append(
                {
                    "latitude": home.latitude,
                    "longitude": home.longitude,
                    "campaign_status": "performed" if performed else "pending",
                    "code": "Mi vivienda" if home.id in owned else "Vivienda compartida",
                }
            )
        else:
            hidden[target.sector_id].extend(group)
    boundaries = list(
        db.scalars(select(Sector).where(Sector.id.in_(selected)).order_by(Sector.name))
    )
    return {
        "progress": counts(rows),
        "coverage": {
            "total": len(grouped),
            "complete": complete,
            "percent": round(100 * complete / len(grouped), 1) if grouped else None,
        },
        "rounds": [
            {**round_view(r), "progress": counts([row for row in rows if row[2].id == r.id])}
            for r in rounds
        ],
        "sectors": [
            {
                "id": s.id,
                "name": s.name,
                "boundary": s.boundary,
                "progress": counts([row for row in selected_rows if row[1].sector_id == s.id]),
                "without_marker": counts(hidden[s.id]),
            }
            for s in boundaries
        ],
        "markers": pins[offset : offset + limit],
        "has_more": len(pins) > offset + limit,
    }
