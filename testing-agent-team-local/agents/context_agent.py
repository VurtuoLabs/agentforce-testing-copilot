"""ContextAgent – single batched pull of Salesforce metadata at mission start."""

import logging

from sqlalchemy.orm import Session

from app.models import Mission, MissionContext
from salesforce.client import SalesforceClient, decrypt_token, soql_string_literal
from salesforce import agent_api, metadata_api

logger = logging.getLogger(__name__)


def run(mission: Mission, db: Session):
    """Fetch all Salesforce context needed for the mission and persist MissionContext."""
    org = mission.org_connection
    client = SalesforceClient(
        instance_url=org.instance_url,
        access_token=decrypt_token(org.access_token_enc),
        refresh_token_enc=org.refresh_token_enc,
    )

    agent_name = mission.agent_api_name
    logger.info("[ContextAgent] Fetching context for agent=%s", agent_name)

    bot_id = agent_api.resolve_bot_id(client, agent_name)
    bundle_name = metadata_api.resolve_bundle_name(client, agent_name)
    script_snapshot = metadata_api.retrieve_agent_script(client, bundle_name)

    bot_label = agent_name
    bot_type = "InternalCopilot"
    try:
        lit = soql_string_literal(agent_name)
        soql = f"SELECT MasterLabel, Description FROM BotDefinition WHERE DeveloperName = '{lit}' LIMIT 1"
        res = client.rest_query(soql)
        records = res.get("records", [])
        if records:
            bot_label = records[0].get("MasterLabel", agent_name)
    except Exception as e:
        logger.warning("[ContextAgent] Could not fetch bot label: %s", e)

    ctx = mission.context
    if ctx is None:
        ctx = MissionContext(mission_id=mission.id)
        db.add(ctx)

    ctx.bot_id = bot_id
    ctx.bot_label = bot_label
    ctx.bundle_name = bundle_name
    ctx.bot_type = bot_type
    ctx.script_snapshot = script_snapshot or ""
    ctx.revision = (ctx.revision or 0) + 1
    ctx.context_json = {
        "agent_api_name": agent_name,
        "bot_id": bot_id,
        "bundle_name": bundle_name,
        "bot_label": bot_label,
        "has_script": bool(script_snapshot),
    }

    db.commit()
    logger.info("[ContextAgent] Context stored (revision=%d, script=%d chars)", ctx.revision, len(ctx.script_snapshot))
    return ctx


def refresh_after_deploy(mission: Mission, db: Session):
    """Light refresh: only re-fetch script snapshot and bump revision."""
    org = mission.org_connection
    client = SalesforceClient(
        instance_url=org.instance_url,
        access_token=decrypt_token(org.access_token_enc),
        refresh_token_enc=org.refresh_token_enc,
    )
    ctx = mission.context
    if ctx and ctx.bundle_name:
        script = metadata_api.retrieve_agent_script(client, ctx.bundle_name)
        if script:
            ctx.script_snapshot = script
            ctx.revision = (ctx.revision or 0) + 1
            db.commit()
            logger.info("[ContextAgent] Script refreshed after deploy (revision=%d)", ctx.revision)
