"""Thin HTTP wrapper for authenticated Salesforce REST calls."""

import httpx
from cryptography.fernet import Fernet

from app.config import settings


def soql_string_literal(value: str) -> str:
    """Escape a value for use inside single-quoted SOQL string literals."""
    return value.replace("'", "''")


def _fernet():
    return Fernet(settings.encryption_key.encode())


def encrypt_token(plaintext: str) -> str:
    return _fernet().encrypt(plaintext.encode()).decode()


def decrypt_token(ciphertext: str) -> str:
    return _fernet().decrypt(ciphertext.encode()).decode()


class SalesforceClient:
    """Stateless HTTP client bound to a single org connection's tokens."""

    def __init__(self, instance_url: str, access_token: str, refresh_token_enc: str | None = None):
        self.instance_url = instance_url.rstrip("/")
        self.access_token = access_token
        self._refresh_token_enc = refresh_token_enc
        self._api = f"/services/data/v{settings.sf_api_version}"

    def _headers(self) -> dict:
        return {
            "Authorization": f"Bearer {self.access_token}",
            "Content-Type": "application/json",
        }

    def _refresh_if_expired(self, response: httpx.Response) -> bool:
        if response.status_code != 401 or not self._refresh_token_enc:
            return False
        refresh_token = decrypt_token(self._refresh_token_enc)
        resp = httpx.post(
            f"{settings.sf_login_url}/services/oauth2/token",
            data={
                "grant_type": "refresh_token",
                "client_id": settings.sf_client_id,
                "client_secret": settings.sf_client_secret,
                "refresh_token": refresh_token,
            },
        )
        if resp.status_code != 200:
            raise SalesforceAuthError(f"Token refresh failed: {resp.text}")
        body = resp.json()
        self.access_token = body["access_token"]
        self.instance_url = body.get("instance_url", self.instance_url)
        return True

    def get(self, path: str, **kwargs) -> httpx.Response:
        url = f"{self.instance_url}{path}"
        resp = httpx.get(url, headers=self._headers(), timeout=60, **kwargs)
        if self._refresh_if_expired(resp):
            resp = httpx.get(url, headers=self._headers(), timeout=60, **kwargs)
        resp.raise_for_status()
        return resp

    def post(self, path: str, **kwargs) -> httpx.Response:
        url = f"{self.instance_url}{path}"
        resp = httpx.post(url, headers=self._headers(), timeout=120, **kwargs)
        if self._refresh_if_expired(resp):
            resp = httpx.post(url, headers=self._headers(), timeout=120, **kwargs)
        resp.raise_for_status()
        return resp

    def patch(self, path: str, **kwargs) -> httpx.Response:
        url = f"{self.instance_url}{path}"
        resp = httpx.patch(url, headers=self._headers(), timeout=120, **kwargs)
        if self._refresh_if_expired(resp):
            resp = httpx.patch(url, headers=self._headers(), timeout=120, **kwargs)
        resp.raise_for_status()
        return resp

    def delete(self, path: str, **kwargs) -> httpx.Response:
        url = f"{self.instance_url}{path}"
        resp = httpx.delete(url, headers=self._headers(), timeout=60, **kwargs)
        if self._refresh_if_expired(resp):
            resp = httpx.delete(url, headers=self._headers(), timeout=60, **kwargs)
        resp.raise_for_status()
        return resp

    def post_multipart(self, path: str, files: dict, data: dict | None = None, **kwargs) -> httpx.Response:
        url = f"{self.instance_url}{path}"
        headers = {"Authorization": f"Bearer {self.access_token}"}
        resp = httpx.post(url, headers=headers, files=files, data=data or {}, timeout=120, **kwargs)
        if self._refresh_if_expired(resp):
            headers = {"Authorization": f"Bearer {self.access_token}"}
            resp = httpx.post(url, headers=headers, files=files, data=data or {}, timeout=120, **kwargs)
        resp.raise_for_status()
        return resp

    # ── convenience queries ──

    def tooling_query(self, soql: str) -> dict:
        # Pass q via params so SOQL quotes/spaces are URL-encoded (raw ?q=... breaks on ')
        return self.get(f"{self._api}/tooling/query/", params={"q": soql}).json()

    def rest_query(self, soql: str) -> dict:
        return self.get(f"{self._api}/query/", params={"q": soql}).json()

    def describe_global(self) -> dict:
        return self.get(f"{self._api}/sobjects/").json()


class SalesforceAuthError(Exception):
    pass
