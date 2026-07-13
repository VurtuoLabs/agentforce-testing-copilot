"""Salesforce Agent API (Agentforce Runtime) – create sessions and send messages."""

import uuid
import logging

from app.config import settings
from salesforce.client import SalesforceClient, soql_string_literal

logger = logging.getLogger(__name__)

API_BASE = f"/services/data/v{settings.sf_api_version}/einstein/ai-agent"


def resolve_bot_id(client: SalesforceClient, developer_name: str) -> str:
    """Resolve DeveloperName to 18-char BotDefinition Id.

    Uses REST SOQL (`/query/`). BotDefinition is not reliably queryable via Tooling
    SOQL in all orgs (Tooling often returns 400); standard query() is supported.
    """
    lit = soql_string_literal(developer_name)
    soql = f"SELECT Id FROM BotDefinition WHERE DeveloperName = '{lit}' LIMIT 1"
    result = client.rest_query(soql)
    records = result.get("records", [])
    if not records:
        raise AgentApiError(f"BotDefinition not found for DeveloperName={developer_name}")
    return records[0]["Id"]


def create_session(client: SalesforceClient, bot_id: str) -> str:
    """Create an agent session, return session id."""
    body = {"externalSessionKey": str(uuid.uuid4())}
    resp = client.post(f"{API_BASE}/agents/{bot_id}/sessions", json=body)
    data = resp.json()
    session_id = data.get("sessionId") or data.get("id")
    if not session_id:
        raise AgentApiError(f"No sessionId in response: {data}")
    return session_id


def send_message(client: SalesforceClient, session_id: str, text: str, sequence_id: int = 1) -> dict:
    """Send a text message, return full response payload."""
    body = {
        "message": {
            "sequenceId": sequence_id,
            "type": "Text",
            "text": text,
        }
    }
    resp = client.post(f"{API_BASE}/sessions/{session_id}/messages", json=body)
    return resp.json()


def end_session(client: SalesforceClient, session_id: str):
    try:
        client.delete(f"{API_BASE}/sessions/{session_id}")
    except Exception as e:
        logger.warning("Failed to end agent session %s: %s", session_id, e)


def extract_response_text(payload: dict) -> str:
    """Pull agent's text reply from the API response payload."""
    messages = payload.get("messages") or payload.get("runtimeEventMessages") or []
    texts = []
    for msg in messages:
        if isinstance(msg, dict):
            text = msg.get("message") or msg.get("text") or ""
            if text:
                texts.append(text)
    return "\n".join(texts) if texts else str(payload)


def run_utterance(client: SalesforceClient, bot_id: str, utterance: str) -> dict:
    """End-to-end: create session → send → capture → end. Returns structured result."""
    session_id = create_session(client, bot_id)
    try:
        raw = send_message(client, session_id, utterance)
        return {
            "session_id": session_id,
            "response_text": extract_response_text(raw),
            "raw": raw,
        }
    finally:
        end_session(client, session_id)


class AgentApiError(Exception):
    pass
