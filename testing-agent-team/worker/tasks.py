"""RQ job definitions – thin wrappers that obtain a DB session and call agent modules."""

import logging

from app.database import SessionLocal
from agents.lead import run_mission

logger = logging.getLogger(__name__)


def start_mission_job(mission_id: str):
    """Root job enqueued by the web endpoint. Runs the full autonomous loop."""
    logger.info("[Worker] Starting mission %s", mission_id)
    db = SessionLocal()
    try:
        run_mission(mission_id, db)
    except Exception:
        logger.exception("[Worker] Mission %s crashed", mission_id)
        raise
    finally:
        db.close()
    logger.info("[Worker] Mission %s finished", mission_id)
