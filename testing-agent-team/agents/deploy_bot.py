"""DeployBot – deploy Agent Script via Metadata API (two-phase) and activate BotVersion."""

import logging
from datetime import datetime, timezone

from sqlalchemy.orm import Session

from app.models import Mission, DeployJob, Iteration
from salesforce.client import SalesforceClient, decrypt_token
from salesforce import metadata_api

logger = logging.getLogger(__name__)


def run(mission: Mission, iteration: Iteration, proposed_script: str, db: Session) -> DeployJob:
    """Deploy the proposed script using two-phase flow and activate the new version."""
    org = mission.org_connection
    client = SalesforceClient(
        instance_url=org.instance_url,
        access_token=decrypt_token(org.access_token_enc),
        refresh_token_enc=org.refresh_token_enc,
    )

    ctx = mission.context
    agent_name = mission.agent_api_name
    bundle_name = ctx.bundle_name if ctx else agent_name
    bot_name = _bot_name_from_bundle(bundle_name)

    deploy_job = DeployJob(
        iteration_id=iteration.id,
        mission_id=mission.id,
        status="deploying",
    )
    db.add(deploy_job)
    db.commit()

    dry_run = (mission.config or {}).get("dry_run", False)
    if dry_run:
        deploy_job.status = "skipped_dry_run"
        deploy_job.completed_at = datetime.now(timezone.utc)
        db.commit()
        logger.info("[DeployBot] Dry-run mode — skipping deploy for %s", agent_name)
        return deploy_job

    try:
        deploy_id, version_name = metadata_api.deploy_two_phase(
            client, agent_name, bundle_name, bot_name, proposed_script,
        )
        deploy_job.sf_deploy_id = deploy_id
        deploy_job.status = "activating"
        db.commit()

        activated = metadata_api.activate_latest_version(client, agent_name)
        if not activated:
            logger.warning("[DeployBot] Activation returned false; agent may already be active or version is locked")

        deploy_job.status = "done"
        deploy_job.completed_at = datetime.now(timezone.utc)
        db.commit()
        logger.info("[DeployBot] Deploy + activate complete for %s (version %s)", agent_name, version_name)

    except Exception as e:
        deploy_job.status = "failed"
        deploy_job.error_message = str(e)
        db.commit()
        logger.error("[DeployBot] Error: %s", e)

    return deploy_job


def _bot_name_from_bundle(bundle_name: str) -> str:
    if "." in bundle_name:
        return bundle_name.split(".")[0]
    if "_" in bundle_name:
        parts = bundle_name.rsplit("_", 1)
        if parts[-1].startswith("v") and parts[-1][1:].isdigit():
            return parts[0]
    return bundle_name
