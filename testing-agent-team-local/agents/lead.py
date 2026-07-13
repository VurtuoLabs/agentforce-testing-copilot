"""Lead Orchestrator – deterministic state machine that drives the autonomous mission loop."""

import logging
from datetime import datetime, timezone

from sqlalchemy.orm import Session

from app.models import (
    Mission, MissionContext, GeneratedCase, Iteration, TestResult,
    ProposedFix, MissionLog,
)
from agents import context_agent, test_generator, runner_pool, judge_panel, fix_author, safety_gate, deploy_bot, visual_runner

logger = logging.getLogger(__name__)


def _log(db: Session, mission_id: str, agent: str, message: str, level: str = "step", detail: dict | None = None):
    entry = MissionLog(mission_id=mission_id, agent=agent, message=message, level=level, detail=detail)
    db.add(entry)
    db.commit()


def _update_status(mission: Mission, status: str, db: Session):
    mission.status = status
    mission.updated_at = datetime.now(timezone.utc)
    db.commit()


def run_mission(mission_id: str, db: Session):
    """Main entry point: run the full autonomous loop."""
    mission = db.query(Mission).get(mission_id)
    if not mission:
        logger.error("Mission %s not found", mission_id)
        return

    try:
        _run_mission_inner(mission, db)
    except Exception as e:
        logger.exception("Mission %s failed with unhandled error", mission_id)
        mission.status = "failed"
        mission.error_message = str(e)
        db.commit()
        _log(db, mission_id, "lead", f"Mission failed: {e}", level="error")


def _run_mission_inner(mission: Mission, db: Session):
    max_iter = mission.max_iterations or 5

    # ── Step 1: Context fetch ──
    _update_status(mission, "context_fetch", db)
    _log(db, mission.id, "lead", "Starting mission — fetching Salesforce context")
    ctx = context_agent.run(mission, db)
    _log(db, mission.id, "context", f"Context ready (script={len(ctx.script_snapshot)} chars, bot={ctx.bot_label})")

    # ── Step 2: Generate test cases ──
    _update_status(mission, "generating", db)
    _log(db, mission.id, "lead", "Generating test cases via DSPy")
    case_specs = test_generator.run(
        script_snapshot=ctx.script_snapshot,
        bot_label=ctx.bot_label or mission.agent_api_name,
        context_json=ctx.context_json or {},
    )
    for spec in case_specs:
        gc = GeneratedCase(
            mission_id=mission.id,
            utterance=spec.utterance,
            expected_topic=spec.expected_topic,
            expected_actions=spec.expected_actions,
            expected_outcome=spec.expected_outcome,
            category=spec.category,
            severity=spec.severity,
        )
        db.add(gc)
    db.commit()
    _log(db, mission.id, "generator", f"Generated {len(case_specs)} test cases")

    dry_run = (mission.config or {}).get("dry_run", False)
    if dry_run:
        _log(db, mission.id, "lead", "Dry-run mode: will skip deploy phase")

    # ── Step 3+: Iterate (execute → judge → fix → gate → deploy → retest) ──
    for iteration_num in range(max_iter):
        db.refresh(mission)
        if mission.status == "stopped":
            _log(db, mission.id, "lead", "Mission stopped by user", level="warn")
            return

        mission.current_iteration = iteration_num
        db.commit()

        iteration = Iteration(
            mission_id=mission.id,
            iteration_number=iteration_num,
            phase="executing",
        )
        db.add(iteration)
        db.commit()

        # ── Execute ──
        _update_status(mission, "executing", db)
        if runner_pool.is_visual_mode(mission):
            ch = runner_pool.channel_url_for_mission(mission)
            en = visual_runner.is_enabled()
            _log(
                db,
                mission.id,
                "lead",
                f"Iteration {iteration_num}: visual (Playwright) run — channel={'set' if ch else 'MISSING'}, runner={'ready' if en else 'NOT INSTALLED'}",
            )
        else:
            _log(db, mission.id, "lead", f"Iteration {iteration_num}: Agent API run")
        results = runner_pool.run_all_cases(mission, iteration, db)
        _log(db, mission.id, "runner", f"Executed {len(results)} cases")

        # ── Judge ──
        _update_status(mission, "judging", db)
        _log(db, mission.id, "lead", f"Iteration {iteration_num}: judging results")
        pending = [r for r in results if r.status == "pending_judge"]
        judge_panel.judge_all_results(pending, db)

        # Tally
        all_results = db.query(TestResult).filter_by(iteration_id=iteration.id).all()
        passed = sum(1 for r in all_results if r.status == "pass")
        failed = sum(1 for r in all_results if r.status == "fail")
        errored = sum(1 for r in all_results if r.status == "error")
        total = len(all_results)
        pass_rate = (passed / total * 100) if total > 0 else 0

        iteration.passed = passed
        iteration.failed = failed
        iteration.total_cases = total
        iteration.pass_rate = pass_rate
        iteration.phase = "judged"
        db.commit()

        _log(db, mission.id, "judge", f"Results: {passed}/{total} passed ({pass_rate:.1f}%), {failed} failed, {errored} errors")

        # ── Check: all pass? ──
        if failed == 0 and errored == 0:
            iteration.phase = "completed"
            iteration.completed_at = datetime.now(timezone.utc)
            db.commit()
            _update_status(mission, "completed", db)
            _log(db, mission.id, "lead", f"All tests passed on iteration {iteration_num}. Mission complete.")
            return

        # Last iteration: no more retries
        if iteration_num >= max_iter - 1:
            iteration.phase = "completed"
            iteration.completed_at = datetime.now(timezone.utc)
            db.commit()
            _update_status(mission, "completed", db)
            _log(db, mission.id, "lead", f"Max iterations ({max_iter}) reached. Final pass rate: {pass_rate:.1f}%")
            return

        # ── Fix ──
        _update_status(mission, "fixing", db)
        _log(db, mission.id, "lead", f"Iteration {iteration_num}: generating fix")
        failure_data = _build_failure_data(all_results, db)
        failure_summary = fix_author.build_failure_summary(failure_data)
        fix_result = fix_author.run(
            current_script=ctx.script_snapshot or "",
            failure_summary=failure_summary,
            agent_context=f"{ctx.bot_label} ({mission.agent_api_name})",
        )

        proposed = ProposedFix(
            iteration_id=iteration.id,
            mission_id=mission.id,
            proposed_script=fix_result["proposed_script"],
            diff_summary=fix_result["diff_summary"],
        )
        db.add(proposed)
        db.commit()
        _log(db, mission.id, "fix", f"Fix proposed: {fix_result['diff_summary'][:200]}")

        # ── Safety Gate ──
        _update_status(mission, "gating", db)
        _log(db, mission.id, "lead", f"Iteration {iteration_num}: safety gate review")
        gate_result = safety_gate.run(
            current_script=ctx.script_snapshot or "",
            proposed_script=fix_result["proposed_script"],
            failure_summary=failure_summary,
        )

        proposed.gate_status = "approved" if gate_result["approved"] else "rejected"
        proposed.gate_reasoning = gate_result.get("reasoning", "")
        proposed.lint_passed = gate_result.get("lint_passed", False)
        proposed.lint_errors = str(gate_result.get("lint_errors", []))
        db.commit()

        if not gate_result["approved"]:
            _log(db, mission.id, "gate", f"Fix REJECTED: {gate_result.get('reasoning', '')[:200]}", level="warn")
            iteration.phase = "gate_rejected"
            iteration.completed_at = datetime.now(timezone.utc)
            db.commit()
            continue

        _log(db, mission.id, "gate", f"Fix APPROVED (confidence={gate_result.get('confidence', 0):.2f})")

        # ── Deploy ──
        if dry_run:
            _log(db, mission.id, "deploy", "Dry-run: skipping deploy. Fix is recorded but not applied.", level="warn")
            iteration.phase = "dry_run_complete"
            iteration.completed_at = datetime.now(timezone.utc)
            db.commit()
            continue

        _update_status(mission, "deploying", db)
        _log(db, mission.id, "lead", f"Iteration {iteration_num}: deploying fix")
        deploy_job = deploy_bot.run(mission, iteration, fix_result["proposed_script"], db)

        if deploy_job.status != "done":
            _log(db, mission.id, "deploy", f"Deploy FAILED: {deploy_job.error_message}", level="error")
            iteration.phase = "deploy_failed"
            iteration.completed_at = datetime.now(timezone.utc)
            db.commit()
            continue

        _log(db, mission.id, "deploy", "Deploy + activation successful")

        # Refresh script snapshot after deploy
        context_agent.refresh_after_deploy(mission, db)

        iteration.phase = "deployed"
        iteration.completed_at = datetime.now(timezone.utc)
        db.commit()

        _log(db, mission.id, "lead", f"Iteration {iteration_num} complete. Proceeding to retest.")

    _update_status(mission, "completed", db)
    _log(db, mission.id, "lead", "Mission loop finished.")


def _build_failure_data(results: list[TestResult], db: Session) -> list[dict]:
    """Build failure data dicts for the fix author."""
    data = []
    for r in results:
        case = db.query(GeneratedCase).get(r.case_id)
        data.append({
            "status": r.status,
            "utterance": case.utterance if case else "",
            "expected_topic": case.expected_topic if case else "",
            "expected_actions": case.expected_actions if case else "",
            "expected_outcome": case.expected_outcome if case else "",
            "actual_response": r.agent_response or "",
            "failure_reason": r.failure_reason or "",
        })
    return data
