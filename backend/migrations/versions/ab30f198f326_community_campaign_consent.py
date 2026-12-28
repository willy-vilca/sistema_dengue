"""Explicit, opt-in community campaign consent."""

import sqlalchemy as sa
from alembic import op

revision = "ab30f198f326"
down_revision = "5dfbb1ea416f"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "properties",
        sa.Column("share_campaign", sa.Boolean(), nullable=False, server_default=sa.false()),
    )


def downgrade():
    op.drop_column("properties", "share_campaign")
