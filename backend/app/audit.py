from sqlalchemy.orm import Session

from .models import AuditEvent, User


def record(
    db: Session,
    actor: User | None,
    action: str,
    entity: str,
    entity_id: str,
    *,
    before: dict | None = None,
    after: dict | None = None,
    reason: str | None = None,
):
    """Only explicitly selected, non-secret fields are passed by the service."""
    db.add(
        AuditEvent(
            actor_id=actor.id if actor else None,
            actor_role=actor.role if actor else "system",
            action=action,
            entity=entity,
            entity_id=entity_id,
            before=before,
            after=after,
            reason=reason,
        )
    )
