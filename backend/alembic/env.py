import os
from alembic import context
from sqlalchemy import create_engine

from app.core.config import get_settings, normalise_database_url
from app.models import Base

config = context.config
target_metadata = Base.metadata


def _url() -> str:
    return normalise_database_url(os.environ.get("DATABASE_URL") or get_settings().database_url)


def run_migrations_online() -> None:
    engine = create_engine(_url())
    with engine.connect() as conn:
        context.configure(connection=conn, target_metadata=target_metadata, compare_type=True)
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    context.configure(url=_url(), target_metadata=target_metadata, literal_binds=True)
    with context.begin_transaction():
        context.run_migrations()
else:
    run_migrations_online()
