"""Redis-backed token bucket for Salesforce API rate limiting.

Each worker acquires a token before making a Salesforce API call.
If the bucket is empty, the worker waits until a token is available.
"""

import time
import logging

from redis import Redis

from app.config import settings
from app.redis_client import redis_from_url

logger = logging.getLogger(__name__)

BUCKET_KEY = "sf_api_rate_bucket"
BUCKET_MAX = settings.agent_api_concurrency
BUCKET_REFILL_INTERVAL = 1.0  # refill one token per second


def _get_redis() -> Redis:
    return redis_from_url(settings.redis_url)


def acquire(timeout: float = 60.0) -> bool:
    """Block until a token is available. Returns True if acquired, False if timed out."""
    r = _get_redis()
    deadline = time.time() + timeout

    while time.time() < deadline:
        pipe = r.pipeline()
        pipe.get(BUCKET_KEY)
        pipe.ttl(BUCKET_KEY)
        current_raw, _ = pipe.execute()

        current = int(current_raw) if current_raw else BUCKET_MAX

        if current > 0:
            new_val = r.decr(BUCKET_KEY)
            if new_val >= 0:
                return True
            r.incr(BUCKET_KEY)

        time.sleep(BUCKET_REFILL_INTERVAL)

    logger.warning("[RateLimiter] Timed out waiting for SF API token")
    return False


def release():
    """Return a token to the bucket."""
    r = _get_redis()
    current_raw = r.get(BUCKET_KEY)
    current = int(current_raw) if current_raw else 0
    if current < BUCKET_MAX:
        r.incr(BUCKET_KEY)


def reset_bucket():
    """Reset the bucket to full capacity."""
    r = _get_redis()
    r.set(BUCKET_KEY, BUCKET_MAX)
