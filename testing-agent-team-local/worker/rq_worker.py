"""RQ worker entrypoint — uses same Redis TLS settings as the web app (Heroku ``rediss://``)."""

import logging
import os

from rq import Worker

from app.redis_client import redis_from_url

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")


def main() -> None:
    url = os.environ.get("REDIS_URL", "redis://localhost:6379/0")
    conn = redis_from_url(url)
    worker = Worker(["default", "cases"], connection=conn)
    worker.work()


if __name__ == "__main__":
    main()
