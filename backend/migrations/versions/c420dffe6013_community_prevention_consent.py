"""Opt-in community inventory and verification, independent of marker consent."""

import sqlalchemy as sa
from alembic import op

revision = "c420dffe6013"
down_revision = "ab30f198f326"
branch_labels = None
depends_on = None


def upgrade():
    for name in ("share_prevention_details", "share_verification"):
        op.add_column(
            "properties", sa.Column(name, sa.Boolean(), nullable=False, server_default=sa.false())
        )
    op.create_check_constraint(
        "ck_community_sharing",
        "properties",
        "(NOT share_campaign OR share_location) AND "
        "(NOT share_prevention_details OR (share_location AND share_prevention)) AND "
        "(NOT share_verification OR share_prevention_details)",
    )


def downgrade():
    op.drop_constraint("ck_community_sharing", "properties", type_="check")
    for name in ("share_verification", "share_prevention_details"):
        op.drop_column("properties", name)
