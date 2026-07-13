"""Salesforce OAuth 2.0 Web Server flow."""

from urllib.parse import urlencode

import httpx
from fastapi import APIRouter, Request
from fastapi.responses import RedirectResponse

from app.config import settings
from app.database import SessionLocal
from app.models import OrgConnection
from salesforce.client import encrypt_token

router = APIRouter(prefix="/auth", tags=["auth"])


@router.get("/salesforce")
def start_oauth():
    params = urlencode({
        "response_type": "code",
        "client_id": settings.sf_client_id,
        "redirect_uri": settings.sf_callback_url,
        "scope": "api refresh_token offline_access",
    })
    return RedirectResponse(f"{settings.sf_login_url}/services/oauth2/authorize?{params}")


@router.get("/callback")
def oauth_callback(code: str, request: Request):
    resp = httpx.post(
        f"{settings.sf_login_url}/services/oauth2/token",
        data={
            "grant_type": "authorization_code",
            "client_id": settings.sf_client_id,
            "client_secret": settings.sf_client_secret,
            "redirect_uri": settings.sf_callback_url,
            "code": code,
        },
    )
    if resp.status_code != 200:
        return {"error": "OAuth token exchange failed", "detail": resp.text}

    body = resp.json()

    db = SessionLocal()
    try:
        org = OrgConnection(
            instance_url=body["instance_url"],
            access_token_enc=encrypt_token(body["access_token"]),
            refresh_token_enc=encrypt_token(body["refresh_token"]),
            org_id=body.get("id", "").split("/")[-2] if body.get("id") else None,
            username=body.get("id", "").split("/")[-1] if body.get("id") else None,
        )
        db.add(org)
        db.commit()
        db.refresh(org)
        org_id = org.id
    finally:
        db.close()

    return RedirectResponse(f"/?org={org_id}")
