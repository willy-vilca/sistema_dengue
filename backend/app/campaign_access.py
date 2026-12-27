"""Campaign permissions, snapshots and transactional history shared by commands and queries."""

from sqlalchemy import select
from sqlalchemy.orm import defer

from .audit import record
from .campaign_models import (
    Campaign,
    CampaignAssignment,
    CampaignEvent,
    CampaignRound,
    CampaignSector,
    CampaignTarget,
    CampaignTask,
)
from .errors import fail
from .models import Sector
from .prevention_service import request_hash, require_replay, sanitize_photo
from .security import allowed_sector_ids
from .territory_models import Property
from .territory_service import accessible_properties


def campaign_sectors(db, campaign):
    return list(
        db.scalars(
            select(CampaignSector.sector_id).where(CampaignSector.campaign_id == campaign.id)
        )
    )


def rounds_for(db, campaign):
    return list(
        db.scalars(
            select(CampaignRound)
            .where(CampaignRound.campaign_id == campaign.id)
            .order_by(CampaignRound.number)
        )
    )


def target_rows(db, campaign, active=True):
    query = select(CampaignTarget).where(CampaignTarget.campaign_id == campaign.id)
    if active:
        query = query.where(CampaignTarget.active.is_(True))
    return list(db.scalars(query))


def visible_tasks(db, user):
    query = (
        select(CampaignTask, CampaignTarget, CampaignRound, Property)
        .join(CampaignTarget, CampaignTarget.id == CampaignTask.target_id)
        .join(CampaignRound, CampaignRound.id == CampaignTask.round_id)
        .join(Property, Property.id == CampaignTarget.property_id)
        .join(Campaign, Campaign.id == CampaignTarget.campaign_id)
    )
    if user.role != "admin":
        query = query.where(Campaign.status != "draft")
    if user.role == "worker":
        sectors = allowed_sector_ids(db, user)
        query = query.where(
            CampaignTask.id.in_(
                select(CampaignAssignment.task_id).where(CampaignAssignment.worker_id == user.id)
            ),
            Property.sector_id.in_(sectors),
            CampaignTarget.sector_id.in_(sectors),
            Property.sector_id == CampaignTarget.sector_id,
        )
    elif user.role == "citizen":
        query = query.where(
            Property.id.in_(accessible_properties(db, user).with_only_columns(Property.id))
        )
    return query


def campaign_query(db, user):
    query = select(Campaign)
    if user.role == "worker":
        query = query.where(
            Campaign.id.in_(visible_tasks(db, user).with_only_columns(CampaignTarget.campaign_id))
        )
    elif user.role == "citizen":
        sector_ids = (
            accessible_properties(db, user)
            .with_only_columns(Property.sector_id)
            .where(Property.status == "active")
        )
        query = query.where(
            Campaign.status != "draft",
            Campaign.id.in_(
                select(CampaignSector.campaign_id).where(CampaignSector.sector_id.in_(sector_ids))
            ),
        )
    return query


def get_campaign(db, user, campaign_id):
    campaign = db.scalar(campaign_query(db, user).where(Campaign.id == campaign_id))
    if campaign is None:
        fail(404, "not_found", "No se encontró la campaña.")
    return campaign


def get_task(db, user, task_id):
    row = db.execute(visible_tasks(db, user).where(CampaignTask.id == task_id)).one_or_none()
    if row is None:
        fail(404, "not_found", "No se encontró la tarea.")
    return row


def assignment_ids(db, task_ids):
    result = {task_id: [] for task_id in task_ids}
    if result:
        for task_id, worker_id in db.execute(
            select(CampaignAssignment.task_id, CampaignAssignment.worker_id)
            .where(CampaignAssignment.task_id.in_(result))
            .order_by(CampaignAssignment.worker_id)
        ):
            result[task_id].append(worker_id)
    return result


def campaign_snapshot(campaign):
    return {
        "status": campaign.status,
        "version": campaign.version,
        "name": campaign.name,
        "start_date": campaign.start_date.isoformat(),
        "end_date": campaign.end_date.isoformat(),
    }


def task_snapshot(task, workers):
    return {
        "status": task.status,
        "version": task.version,
        "worker_ids": workers,
        "executor_id": task.executor_id,
        "executed_at": task.executed_at.isoformat() if task.executed_at else None,
        "next_date": task.next_date.isoformat() if task.next_date else None,
    }


def replay(db, user, payload, target):
    fingerprint = request_hash(payload, target)
    event = db.scalar(
        select(CampaignEvent)
        .options(defer(CampaignEvent.photo))
        .where(
            CampaignEvent.actor_id == user.id, CampaignEvent.request_id == str(payload.request_id)
        )
    )
    if event:
        require_replay(event, fingerprint)
    return event, fingerprint


def log_event(
    db,
    user,
    campaign,
    payload,
    fingerprint,
    kind,
    after,
    *,
    before=None,
    note="",
    task=None,
    photo=None,
):
    image, image_type = sanitize_photo(photo)
    db.add(
        CampaignEvent(
            campaign_id=campaign.id,
            task_id=task.id if task else None,
            actor_id=user.id,
            actor_role=user.role,
            request_id=str(payload.request_id),
            request_hash=fingerprint,
            kind=kind,
            before=before,
            after=after,
            note=note,
            photo=image,
            photo_type=image_type,
        )
    )
    # General audit contains only operational identifiers/status, not incident text or evidence.
    record(
        db,
        user,
        "campaign." + kind,
        "campaign",
        campaign.id,
        after={
            "task_id": task.id if task else None,
            "status": after.get("status"),
            "version": after.get("version"),
        },
    )


def sector_names(db, ids):
    return dict(db.execute(select(Sector.id, Sector.name).where(Sector.id.in_(ids))).all())
