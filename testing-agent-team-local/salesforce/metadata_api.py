"""Salesforce Metadata API – deploy Agent Script zip, poll status, activate BotVersion.

Mirrors the zip layout from AgentScriptMetadataDeployer.cls:
  package.xml
  aiAuthoringBundles/{bundleName}/{botName}.agent          <- script content
  aiAuthoringBundles/{bundleName}/{botName}.bundle-meta.xml <- bundle metadata

Two-phase deploy flow (matching Apex):
  Phase 1: Deploy a new BotVersion (draft) when no usable draft exists.
  Phase 2: Deploy AiAuthoringBundle with target={bot}.{version} to commit it.
"""

import io
import json
import time
import base64
import zipfile
import logging

from app.config import settings
from salesforce.client import SalesforceClient, soql_string_literal

logger = logging.getLogger(__name__)

API_VERSION = settings.sf_api_version


# ── zip builders ──

def build_agent_script_zip(bundle_name: str, bot_name: str, script_content: str, target: str | None = None) -> bytes:
    """Build a Metadata API deploy zip for AiAuthoringBundle."""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as zf:
        package_xml = (
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<Package xmlns="http://soap.sforce.com/2006/04/metadata">'
            f"<types><members>{bundle_name}</members><name>AiAuthoringBundle</name></types>"
            f"<version>{API_VERSION}</version>"
            "</Package>"
        )
        zf.writestr("package.xml", package_xml)

        agent_path = f"aiAuthoringBundles/{bundle_name}/{bot_name}.agent"
        zf.writestr(agent_path, script_content)

        target_xml = ""
        if target:
            safe_target = target.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
            target_xml = f"<target>{safe_target}</target>"
        bundle_meta = (
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<AiAuthoringBundle xmlns="http://soap.sforce.com/2006/04/metadata">'
            f"<bundleType>AGENT</bundleType>{target_xml}"
            "</AiAuthoringBundle>"
        )
        meta_path = f"aiAuthoringBundles/{bundle_name}/{bot_name}.bundle-meta.xml"
        zf.writestr(meta_path, bundle_meta)

    return buf.getvalue()


def build_bot_version_zip(agent_api_name: str, version_name: str, entry_dialog: str = "Main_Menu") -> bytes:
    """Build a deploy zip that creates a new BotVersion (draft).
    BotVersion must be embedded as a child of the parent Bot element.
    """
    bot_xml = (
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Bot xmlns="http://soap.sforce.com/2006/04/metadata">'
        "<type>InternalCopilot</type>"
        f"<botVersions><fullName>{_esc(version_name)}</fullName>"
        f"<entryDialog>{_esc(entry_dialog)}</entryDialog></botVersions>"
        "</Bot>"
    )
    package_xml = (
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Package xmlns="http://soap.sforce.com/2006/04/metadata">'
        f"<types><members>{agent_api_name}</members><name>Bot</name></types>"
        f"<version>{API_VERSION}</version>"
        "</Package>"
    )
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("package.xml", package_xml)
        zf.writestr(f"bots/{agent_api_name}.bot", bot_xml)
    return buf.getvalue()


# ── deploy via REST Metadata API ──

def deploy_zip(client: SalesforceClient, zip_bytes: bytes) -> str:
    """Submit a Metadata API deploy request. Returns async deploy id."""
    deploy_options = json.dumps({
        "deployOptions": {
            "allowMissingFiles": False,
            "autoUpdatePackage": False,
            "checkOnly": False,
            "singlePackage": True,
            "rollbackOnError": True,
            "testLevel": "NoTestRun",
        }
    })
    resp = client.post_multipart(
        f"/services/data/v{API_VERSION}/metadata/deployRequest",
        files={"file": ("deploy.zip", zip_bytes, "application/zip")},
        data={"json": deploy_options},
    )
    body = resp.json()
    deploy_id = body.get("id") or body.get("asyncId")
    if not deploy_id:
        raise MetadataApiError(f"No deploy id in response: {body}")
    logger.info("Metadata deploy started: %s", deploy_id)
    return deploy_id


def poll_deploy_status(client: SalesforceClient, deploy_id: str) -> dict:
    """Poll once. Returns {done, success, errorMessage}."""
    resp = client.get(
        f"/services/data/v{API_VERSION}/metadata/deployRequest/{deploy_id}?includeDetails=true"
    )
    body = resp.json()
    deploy_result = body.get("deployResult", body)
    done = deploy_result.get("done", deploy_result.get("status") == "Succeeded")
    success = deploy_result.get("success", False)
    error = deploy_result.get("errorMessage", "")
    if not success and done:
        details = deploy_result.get("details", {})
        failures = details.get("componentFailures", [])
        if isinstance(failures, list):
            for f in failures[:5]:
                error += f" | {f.get('fileName','')}: {f.get('problem','')}"
    return {"done": done, "success": success, "errorMessage": error}


def poll_deploy_until_done(client: SalesforceClient, deploy_id: str, max_polls: int = 60, interval: float = 3.0) -> dict:
    """Block until deploy finishes."""
    for _ in range(max_polls):
        result = poll_deploy_status(client, deploy_id)
        if result["done"]:
            return result
        time.sleep(interval)
    return {"done": False, "success": False, "errorMessage": "Deploy polling timed out"}


# ── two-phase deploy orchestration ──

def has_usable_draft(client: SalesforceClient, agent_api_name: str) -> tuple[bool, str | None]:
    """Check if there's a non-Active BotVersion created after the current Active one.
    Returns (has_draft, version_developer_name).
    """
    active_created = _get_active_version_created_date(client, agent_api_name)
    lit = soql_string_literal(agent_api_name)
    soql = (
        f"SELECT Id, DeveloperName, Status, CreatedDate FROM BotVersion "
        f"WHERE BotDefinition.DeveloperName = '{lit}' "
        f"AND Status != 'Active' ORDER BY CreatedDate DESC LIMIT 1"
    )
    result = client.rest_query(soql)
    records = result.get("records", [])
    if not records:
        return False, None
    rec = records[0]
    if active_created and rec.get("CreatedDate", "") <= active_created:
        return False, None
    return True, rec.get("DeveloperName")


def deploy_two_phase(
    client: SalesforceClient,
    agent_api_name: str,
    bundle_name: str,
    bot_name: str,
    script_content: str,
) -> tuple[str, str]:
    """Full two-phase deploy. Returns (final_deploy_id, version_name).

    Phase 1 (conditional): If no usable draft BotVersion exists, deploy a new
    BotVersion via Bot metadata to create a draft.
    Phase 2: Deploy AiAuthoringBundle with target={agent}.{version}.
    """
    has_draft, draft_version = has_usable_draft(client, agent_api_name)

    if has_draft and draft_version:
        version_name = draft_version
        logger.info("[MetadataAPI] Reusing existing draft BotVersion: %s", version_name)
    else:
        version_name = compute_next_version_name(client, agent_api_name)
        logger.info("[MetadataAPI] Phase 1: Creating new BotVersion draft %s", version_name)
        phase1_zip = build_bot_version_zip(agent_api_name, version_name)
        phase1_id = deploy_zip(client, phase1_zip)
        phase1_result = poll_deploy_until_done(client, phase1_id)
        if not phase1_result.get("success"):
            raise MetadataApiError(f"Phase 1 (BotVersion) deploy failed: {phase1_result.get('errorMessage')}")
        logger.info("[MetadataAPI] Phase 1 complete: BotVersion %s created", version_name)

    target = f"{agent_api_name}.{version_name}"
    logger.info("[MetadataAPI] Phase 2: Deploying AiAuthoringBundle with target=%s", target)
    phase2_zip = build_agent_script_zip(bundle_name, bot_name, script_content, target=target)
    phase2_id = deploy_zip(client, phase2_zip)
    phase2_result = poll_deploy_until_done(client, phase2_id)
    if not phase2_result.get("success"):
        raise MetadataApiError(f"Phase 2 (AiAuthoring) deploy failed: {phase2_result.get('errorMessage')}")
    logger.info("[MetadataAPI] Phase 2 complete")

    return phase2_id, version_name


# ── activate ──

def compute_next_version_name(client: SalesforceClient, agent_api_name: str) -> str:
    lit = soql_string_literal(agent_api_name)
    soql = (
        f"SELECT DeveloperName FROM BotVersion "
        f"WHERE BotDefinition.DeveloperName = '{lit}' ORDER BY CreatedDate DESC"
    )
    result = client.rest_query(soql)
    max_num = 0
    for rec in result.get("records", []):
        dn = rec.get("DeveloperName", "")
        if dn.startswith("v") and dn[1:].isdigit():
            max_num = max(max_num, int(dn[1:]))
    return f"v{max_num + 1}"


def activate_latest_version(client: SalesforceClient, agent_api_name: str) -> bool:
    """Activate the most recent non-Active BotVersion via Connect REST API.

    Tooling PATCH on BotVersion returns 404; use the Connect endpoint instead.
    Matches AgentVersionActivationService.cls in force-app.
    """
    lit = soql_string_literal(agent_api_name)
    soql = (
        f"SELECT Id, DeveloperName, Status FROM BotVersion "
        f"WHERE BotDefinition.DeveloperName = '{lit}' "
        f"AND Status != 'Active' ORDER BY CreatedDate DESC LIMIT 1"
    )
    result = client.rest_query(soql)
    records = result.get("records", [])
    if not records:
        logger.warning("No draft BotVersion found to activate for %s", agent_api_name)
        return False

    version_id = records[0]["Id"]
    logger.info("Activating BotVersion %s (%s)", version_id, records[0].get("DeveloperName"))
    path = f"/services/data/v{API_VERSION}/connect/bot-versions/{version_id}/activation"
    try:
        resp = client.post(path, json={"status": "Active"})
        return resp.status_code in (200, 201, 204)
    except Exception as e:
        logger.error("BotVersion activation failed: %s", e)
        return False


def _get_active_version_created_date(client: SalesforceClient, agent_api_name: str) -> str | None:
    lit = soql_string_literal(agent_api_name)
    soql = (
        f"SELECT CreatedDate FROM BotVersion "
        f"WHERE BotDefinition.DeveloperName = '{lit}' AND Status = 'Active' LIMIT 1"
    )
    result = client.rest_query(soql)
    records = result.get("records", [])
    return records[0].get("CreatedDate") if records else None


# ── retrieve ──

def retrieve_agent_script(client: SalesforceClient, bundle_name: str) -> str | None:
    """Retrieve current Agent Script content via Metadata API retrieve."""
    try:
        resp = client.post(
            f"/services/data/v{API_VERSION}/metadata/retrieveRequest",
            json={
                "apiVersion": float(API_VERSION),
                "singlePackage": True,
                "unpackaged": {
                    "types": [{"members": [bundle_name], "name": "AiAuthoringBundle"}],
                    "version": API_VERSION,
                },
            },
        )
        body = resp.json()
        retrieve_id = body.get("id")
        if not retrieve_id:
            logger.warning("No retrieve id returned for bundle %s", bundle_name)
            return None
    except Exception as e:
        logger.warning("Retrieve request failed for %s: %s", bundle_name, e)
        return None

    for attempt in range(30):
        time.sleep(2)
        try:
            status_resp = client.get(
                f"/services/data/v{API_VERSION}/metadata/retrieveRequest/{retrieve_id}?includeZip=true"
            )
            status = status_resp.json()
            if status.get("done"):
                zip_base64 = status.get("zipFile")
                if zip_base64:
                    return _extract_agent_from_zip(zip_base64, bundle_name)
                logger.warning("Retrieve done but no zipFile for %s", bundle_name)
                return None
        except Exception as e:
            logger.warning("Retrieve poll attempt %d failed: %s", attempt, e)
            if attempt >= 5:
                return None
    return None


def resolve_bundle_name(client: SalesforceClient, agent_api_name: str) -> str | None:
    """Try to discover bundle name for an agent via Tooling API."""
    for obj_name in ("GenAiPlannerBundle", "AiAuthoringBundle"):
        try:
            soql = f"SELECT DeveloperName FROM {obj_name} WHERE DeveloperName LIKE '%{agent_api_name}%' LIMIT 1"
            result = client.tooling_query(soql)
            records = result.get("records", [])
            if records:
                return records[0]["DeveloperName"]
        except Exception:
            continue
    return agent_api_name


def _extract_agent_from_zip(zip_base64: str, bundle_name: str) -> str | None:
    try:
        zip_bytes = base64.b64decode(zip_base64)
        with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
            for name in zf.namelist():
                if name.endswith(".agent") and bundle_name in name:
                    return zf.read(name).decode("utf-8")
    except Exception as e:
        logger.warning("Failed to extract agent from retrieve zip: %s", e)
    return None


def _esc(s: str) -> str:
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


class MetadataApiError(Exception):
    pass
