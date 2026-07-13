"""RunnerPool – execute test cases against Agent API or in-browser (Playwright).

Supports two execution modes (``mission.config["execution_mode"]``):
  - ``agent_api`` (default): Salesforce Agent API with rate limiting.
  - ``visual``: same Playwright stack as repo ``visual-test-service`` (batched in
    ``run_all_cases`` for one browser session).

Distributed per-case jobs (``run_single_case_job``) honor the same mode.
"""

from __future__ import annotations

import json
import logging
import time

from sqlalchemy.orm import Session

from app.config import settings
from app.models import Mission, GeneratedCase, TestResult, Iteration
from salesforce.client import SalesforceClient, decrypt_token
from salesforce import agent_api
from agents import rate_limiter
from agents import visual_runner

logger = logging.getLogger(__name__)


def _mission_config(mission: Mission) -> dict:
    return mission.config if isinstance(mission.config, dict) else {}


def is_visual_mode(mission: Mission) -> bool:
    return (_mission_config(mission).get("execution_mode") or "agent_api").lower() == "visual"


def channel_url_for_mission(mission: Mission) -> str:
    cfg = _mission_config(mission)
    url = (cfg.get("visual_channel_url") or "").strip()
    if url:
        return url
    return (settings.visual_channel_url or "").strip()


def _visual_batch_timeout_sec(mission: Mission, num_cases: int) -> float:
    cfg = _mission_config(mission)
    explicit = cfg.get("visual_timeout_sec")
    if explicit is not None:
        try:
            return max(30.0, float(explicit))
        except (TypeError, ValueError):
            pass
    # Default: allow ~2 min per case, capped at 1 h
    return min(3600.0, 60.0 + 120.0 * max(1, num_cases))


def _case_to_playwright_dict(case: GeneratedCase) -> dict:
    return {
        "id": case.id,
        "utterance": case.utterance,
        "expectedOutcome": (case.expected_outcome or "").strip() or None,
    }


def _make_client(mission: Mission) -> SalesforceClient:
    org = mission.org_connection
    return SalesforceClient(
        instance_url=org.instance_url,
        access_token=decrypt_token(org.access_token_enc),
        refresh_token_enc=org.refresh_token_enc,
    )


def _persist_visual_result(
    mission: Mission,
    case: GeneratedCase,
    iteration: Iteration,
    db: Session,
    row: dict,
    *,
    start_time: float,
) -> TestResult:
    """Map one Playwright result row to TestResult."""
    result = TestResult(
        iteration_id=iteration.id,
        case_id=case.id,
        mission_id=mission.id,
    )
    elapsed_ms = (time.time() - start_time) * 1000
    latency = row.get("latencyMs")
    if latency is not None:
        try:
            result.latency_ms = float(latency)
        except (TypeError, ValueError):
            result.latency_ms = elapsed_ms
    else:
        result.latency_ms = elapsed_ms

    result.agent_response = row.get("responseText") or ""
    result.conversation_log = json.dumps(row, default=str)
    vs = (row.get("visualStatus") or "").lower()
    fr = row.get("failureReason") or ""

    if vs == "skipped" or (not result.agent_response and fr):
        result.status = "error"
        result.failure_reason = fr or "Visual run skipped or empty response"
    else:
        result.status = "pending_judge"

    db.add(result)
    db.commit()
    db.refresh(result)
    return result


def run_case(mission: Mission, case: GeneratedCase, iteration: Iteration, db: Session) -> TestResult:
    """Execute a single test case (Agent API or one-case Playwright)."""
    if is_visual_mode(mission):
        return run_case_visual(mission, case, iteration, db)
    return run_case_agent_api(mission, case, iteration, db)


def run_case_visual(mission: Mission, case: GeneratedCase, iteration: Iteration, db: Session) -> TestResult:
    """Run one generated case via Playwright (single browser session for this case)."""
    start = time.time()
    channel = channel_url_for_mission(mission)
    result = TestResult(
        iteration_id=iteration.id,
        case_id=case.id,
        mission_id=mission.id,
    )

    if not channel:
        result.status = "error"
        result.failure_reason = "Visual mode requires visual_channel_url (mission or VISUAL_CHANNEL_URL)"
        result.latency_ms = 0
        db.add(result)
        db.commit()
        db.refresh(result)
        return result

    if not visual_runner.is_enabled():
        result.status = "error"
        result.failure_reason = (
            "Playwright runner not available — run `npm ci` in playwright_runner/ and ensure Node is on PATH"
        )
        result.latency_ms = 0
        db.add(result)
        db.commit()
        db.refresh(result)
        return result

    timeout = _visual_batch_timeout_sec(mission, 1)
    rows = visual_runner.run_visual_cases(channel, [_case_to_playwright_dict(case)], timeout_sec=timeout)
    row = rows[0] if rows else {}
    return _persist_visual_result(mission, case, iteration, db, row, start_time=start)


def run_case_agent_api(mission: Mission, case: GeneratedCase, iteration: Iteration, db: Session) -> TestResult:
    """Execute a single test case against the agent with rate-limited SF API access."""
    client = _make_client(mission)
    ctx = mission.context
    bot_id = ctx.bot_id if ctx else agent_api.resolve_bot_id(client, mission.agent_api_name)

    result = TestResult(
        iteration_id=iteration.id,
        case_id=case.id,
        mission_id=mission.id,
    )

    rate_limiter.acquire(timeout=120)
    start = time.time()
    try:
        response = agent_api.run_utterance(client, bot_id, case.utterance)
        elapsed_ms = (time.time() - start) * 1000

        result.agent_response = response.get("response_text", "")
        result.conversation_log = str(response.get("raw", ""))
        result.latency_ms = elapsed_ms
        result.status = "pending_judge"
    except Exception as e:
        elapsed_ms = (time.time() - start) * 1000
        logger.error("[RunnerPool] Case %s failed: %s", case.id, e)
        result.status = "error"
        result.failure_reason = str(e)
        result.latency_ms = elapsed_ms
    finally:
        rate_limiter.release()

    db.add(result)
    db.commit()
    db.refresh(result)
    return result


def run_single_case_job(mission_id: str, case_id: str, iteration_id: str):
    """RQ job entry point for distributed per-case execution."""
    from app.database import SessionLocal

    db = SessionLocal()
    try:
        mission = db.query(Mission).get(mission_id)
        case = db.query(GeneratedCase).get(case_id)
        iteration = db.query(Iteration).get(iteration_id)
        if mission and case and iteration:
            run_case(mission, case, iteration, db)
    finally:
        db.close()


def run_all_cases(mission: Mission, iteration: Iteration, db: Session) -> list[TestResult]:
    """Run all generated cases. Visual mode uses one Playwright process for the full suite."""
    if is_visual_mode(mission):
        return run_all_cases_visual(mission, iteration, db)
    cases = db.query(GeneratedCase).filter_by(mission_id=mission.id).all()
    results = []
    for case in cases:
        r = run_case_agent_api(mission, case, iteration, db)
        results.append(r)
    return results


def run_all_cases_visual(mission: Mission, iteration: Iteration, db: Session) -> list[TestResult]:
    """Run all cases in one browser session (matches visual-test-service batching)."""
    start_batch = time.time()
    cases = db.query(GeneratedCase).filter_by(mission_id=mission.id).order_by(GeneratedCase.created_at).all()
    channel = channel_url_for_mission(mission)
    results: list[TestResult] = []

    if not cases:
        return results

    if not channel:
        for case in cases:
            r = TestResult(
                iteration_id=iteration.id,
                case_id=case.id,
                mission_id=mission.id,
                status="error",
                failure_reason="Visual mode requires visual_channel_url (mission or VISUAL_CHANNEL_URL)",
                latency_ms=0,
            )
            db.add(r)
            db.commit()
            db.refresh(r)
            results.append(r)
        return results

    if not visual_runner.is_enabled():
        msg = "Playwright runner not available — run `npm ci` in playwright_runner/ and ensure Node is on PATH"
        for case in cases:
            r = TestResult(
                iteration_id=iteration.id,
                case_id=case.id,
                mission_id=mission.id,
                status="error",
                failure_reason=msg,
                latency_ms=0,
            )
            db.add(r)
            db.commit()
            db.refresh(r)
            results.append(r)
        return results

    payload = [_case_to_playwright_dict(c) for c in cases]
    timeout = _visual_batch_timeout_sec(mission, len(cases))
    rows = visual_runner.run_visual_cases(channel, payload, timeout_sec=timeout)

    # Align rows to cases by id when possible
    by_id = {str(r.get("testCaseId")): r for r in rows if r.get("testCaseId") is not None}

    for i, case in enumerate(cases):
        row = by_id.get(case.id)
        if row is None and i < len(rows):
            row = rows[i]
        if row is None:
            row = {
                "testCaseId": case.id,
                "responseText": "",
                "passed": False,
                "failureReason": "No result returned for this case from Playwright runner",
                "visualStatus": "Error",
            }
        results.append(_persist_visual_result(mission, case, iteration, db, row, start_time=start_batch))

    return results


def run_all_cases_distributed(mission: Mission, iteration: Iteration, db: Session):
    """Enqueue one RQ job per case for parallel execution across workers."""
    from rq import Queue

    from app.redis_client import redis_from_url

    cases = db.query(GeneratedCase).filter_by(mission_id=mission.id).all()
    redis_conn = redis_from_url(settings.redis_url)
    q = Queue("cases", connection=redis_conn)

    jobs = []
    for case in cases:
        job = q.enqueue(
            run_single_case_job,
            mission.id,
            case.id,
            iteration.id,
            job_timeout="10m",
        )
        jobs.append(job)

    logger.info("[RunnerPool] Enqueued %d case jobs for iteration %s", len(jobs), iteration.id)
    return jobs
