"""Optional Playwright-based visual test runner.

Runs the same Node + Playwright stack as ``visual-test-service`` in this repo,
via ``playwright_runner/run-cli.js`` (subprocess). No external HTTP service.

Disabled when ``node`` is missing, the runner directory is absent, or
``npm install`` has not been run under ``playwright_runner/``.
"""

from __future__ import annotations

import json
import logging
import os
import shutil
import subprocess
from pathlib import Path

from app.config import settings

logger = logging.getLogger(__name__)


def _package_root() -> Path:
    return Path(__file__).resolve().parent.parent


def _runner_root() -> Path | None:
    if settings.playwright_runner_dir:
        p = Path(settings.playwright_runner_dir).expanduser().resolve()
        if p.is_dir() and (p / "package.json").is_file():
            return p
        return None
    default = _package_root() / "playwright_runner"
    if default.is_dir() and (default / "package.json").is_file():
        return default
    return None


def is_enabled() -> bool:
    root = _runner_root()
    if not root:
        return False
    if not shutil.which("node"):
        return False
    if not (root / "node_modules" / "playwright").is_dir():
        return False
    return True


def run_visual_cases(
    channel_url: str,
    test_cases: list[dict],
    timeout_sec: float = 180.0,
) -> list[dict]:
    """Run one or more utterances against a public channel URL. Returns result dicts from Playwright."""
    if not channel_url or not test_cases:
        return [
            {
                "testCaseId": test_cases[0].get("id") if test_cases else None,
                "responseText": "",
                "passed": False,
                "failureReason": "channel_url and test_cases required",
                "visualStatus": "skipped",
            }
        ]

    if not is_enabled():
        logger.info("[VisualRunner] Skipped: node/playwright_runner not available")
        return [
            {
                "testCaseId": tc.get("id"),
                "responseText": "",
                "passed": False,
                "failureReason": "Playwright runner not configured (install Node deps in playwright_runner/)",
                "visualStatus": "skipped",
            }
            for tc in test_cases
        ]

    root = _runner_root()
    cli = root / "run-cli.js"
    payload = json.dumps({"channelUrl": channel_url, "testCases": test_cases})
    env = os.environ.copy()
    # Heroku / CI: prefer browsers shipped with npm install (postinstall)
    browsers_path = root / "node_modules" / "playwright-core" / ".local-browsers"
    if browsers_path.is_dir():
        env.setdefault(
            "PLAYWRIGHT_BROWSERS_PATH",
            str(browsers_path),
        )

    try:
        proc = subprocess.run(
            ["node", str(cli)],
            input=payload.encode("utf-8"),
            capture_output=True,
            timeout=timeout_sec,
            cwd=str(root),
            env=env,
        )
    except subprocess.TimeoutExpired:
        logger.error("[VisualRunner] Subprocess timed out after %.0fs", timeout_sec)
        return [
            {
                "testCaseId": tc.get("id"),
                "responseText": "",
                "passed": False,
                "failureReason": f"Visual runner timed out after {timeout_sec:.0f}s",
                "visualStatus": "Timeout",
            }
            for tc in test_cases
        ]
    except Exception as e:
        logger.error("[VisualRunner] Subprocess failed: %s", e)
        return [
            {
                "testCaseId": tc.get("id"),
                "responseText": "",
                "passed": False,
                "failureReason": str(e),
                "visualStatus": "Error",
            }
            for tc in test_cases
        ]

    if proc.stderr:
        err = proc.stderr.decode("utf-8", errors="replace").strip()
        if err:
            logger.debug("[VisualRunner] stderr: %s", err[:2000])

    try:
        out = proc.stdout.decode("utf-8")
        results = json.loads(out)
        if not isinstance(results, list):
            raise ValueError("runner did not return a JSON array")
        return results
    except (json.JSONDecodeError, ValueError) as e:
        logger.error("[VisualRunner] Bad JSON from runner: %s", e)
        preview = proc.stdout.decode("utf-8", errors="replace")[:500]
        return [
            {
                "testCaseId": tc.get("id"),
                "responseText": "",
                "passed": False,
                "failureReason": f"Invalid runner output: {e}; preview={preview!r}",
                "visualStatus": "Error",
            }
            for tc in test_cases
        ]


def run_visual_utterance(
    utterance: str,
    *,
    channel_url: str | None = None,
    expected_outcome: str = "",
    test_case_id: str = "visual-1",
    instance_url: str = "",
    access_token: str = "",
    agent_api_name: str = "",
) -> dict:
    """Single-utterance helper compatible with Agent API-style result dicts.

    ``instance_url`` / ``access_token`` / ``agent_api_name`` are ignored; kept for
    call-site compatibility with older HTTP-based wiring.

    ``channel_url`` defaults to ``settings.visual_channel_url`` when omitted.
    """
    _ = (instance_url, access_token, agent_api_name)
    url = (channel_url or settings.visual_channel_url or "").strip()
    if not url:
        return {
            "response_text": "",
            "raw": {"error": "No visual channel URL (set VISUAL_CHANNEL_URL or pass channel_url)"},
            "session_id": "",
            "visual": True,
        }

    cases = [
        {
            "id": test_case_id,
            "utterance": utterance,
            "expectedOutcome": expected_outcome or None,
        }
    ]
    rows = run_visual_cases(url, cases)
    r = rows[0] if rows else {}
    return {
        "response_text": r.get("responseText", ""),
        "raw": r,
        "session_id": "",
        "visual": True,
    }
