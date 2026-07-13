"""Redis client factory.

Heroku Redis exposes ``rediss://`` URLs whose TLS chain includes a cert that is not
trusted by Python's default CA bundle, which raises
``SSLCertVerificationError: self-signed certificate in certificate chain``.
For ``rediss://`` we disable peer certificate verification (encryption still applies).
"""

from __future__ import annotations

import ssl

from redis import Redis


def redis_from_url(url: str) -> Redis:
    if url.startswith("rediss://"):
        return Redis.from_url(url, ssl_cert_reqs=ssl.CERT_NONE)
    return Redis.from_url(url)
