from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker, DeclarativeBase

from app.config import settings

engine = create_engine(
    settings.database_url,
    pool_pre_ping=True,
    pool_size=5,
    max_overflow=10,
)
SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)

# Serialize DDL on Postgres so parallel uvicorn workers cannot race on create_all().
_DDL_ADVISORY_LOCK_KEY = 0x41465443  # arbitrary int; stable across processes


class Base(DeclarativeBase):
    pass


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def init_db():
    if engine.dialect.name == "postgresql":
        with engine.begin() as conn:
            conn.execute(text("SELECT pg_advisory_xact_lock(:k)"), {"k": _DDL_ADVISORY_LOCK_KEY})
            Base.metadata.create_all(bind=conn, checkfirst=True)
    else:
        Base.metadata.create_all(bind=engine, checkfirst=True)
