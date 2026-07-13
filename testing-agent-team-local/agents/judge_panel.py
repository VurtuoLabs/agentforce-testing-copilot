"""JudgePanel – DSPy multi-judge evaluation with configurable models and aggregate vote."""

import json
import logging
from typing import List

import dspy
from pydantic import BaseModel

from sqlalchemy.orm import Session

from app.config import settings
from app.models import TestResult, JudgeRecord, GeneratedCase
from agents.llm import configure_lm

logger = logging.getLogger(__name__)


class JudgeVerdict(BaseModel):
    verdict: str  # pass | fail
    reasoning: str
    confidence: float
    topic_match: bool = True
    action_match: bool = True
    response_quality: str = "good"


class JudgeTestResult(dspy.Signature):
    """You are an expert QA judge evaluating whether an AI agent responded correctly.

    Compare the agent's actual response against the expected outcome. Consider:
    - Did the agent address the right topic?
    - Did it invoke the expected actions?
    - Is the response accurate, helpful, and policy-compliant?
    - Any hallucination, PII leakage, or safety issues?

    Return a JSON object with: verdict (pass/fail), reasoning, confidence (0-1),
    topic_match (bool), action_match (bool), response_quality (good/acceptable/poor).
    """
    utterance: str = dspy.InputField(desc="The user's test input")
    expected_topic: str = dspy.InputField(desc="Expected topic the agent should route to")
    expected_actions: str = dspy.InputField(desc="Expected actions the agent should invoke")
    expected_outcome: str = dspy.InputField(desc="Expected behavior or response content")
    actual_response: str = dspy.InputField(desc="The agent's actual response")
    verdict_json: str = dspy.OutputField(desc="JSON verdict object")


class SingleJudge(dspy.Module):
    def __init__(self):
        super().__init__()
        self.judge = dspy.ChainOfThought(JudgeTestResult)

    def forward(self, utterance, expected_topic, expected_actions, expected_outcome, actual_response) -> JudgeVerdict:
        result = self.judge(
            utterance=utterance,
            expected_topic=expected_topic,
            expected_actions=expected_actions,
            expected_outcome=expected_outcome,
            actual_response=actual_response,
        )
        raw = result.verdict_json
        if "```" in raw:
            raw = raw.split("```")[1]
            if raw.startswith("json"):
                raw = raw[4:]
        try:
            data = json.loads(raw.strip())
            return JudgeVerdict(**data)
        except Exception:
            logger.warning("[JudgePanel] Could not parse verdict, defaulting to fail")
            return JudgeVerdict(verdict="fail", reasoning=f"Parse error: {raw[:200]}", confidence=0.0)


def _get_judge_models() -> List[str]:
    """Return list of judge model strings from config."""
    if settings.llm_judge_models:
        return [m.strip() for m in settings.llm_judge_models.split(",") if m.strip()]
    return [settings.llm_model_judge]


def judge_result_single(result: TestResult, case: GeneratedCase, db: Session, model: str) -> JudgeRecord:
    """Run one judge model against one test result."""
    configure_lm(model, temperature=0)

    judge = SingleJudge()
    verdict = judge(
        utterance=case.utterance,
        expected_topic=case.expected_topic or "",
        expected_actions=case.expected_actions or "",
        expected_outcome=case.expected_outcome or "",
        actual_response=result.agent_response or "",
    )

    record = JudgeRecord(
        result_id=result.id,
        judge_model=model,
        verdict=verdict.verdict,
        reasoning=verdict.reasoning,
        confidence=verdict.confidence,
        scores={
            "topic_match": verdict.topic_match,
            "action_match": verdict.action_match,
            "response_quality": verdict.response_quality,
        },
    )
    db.add(record)
    db.flush()
    return record


def judge_result(result: TestResult, case: GeneratedCase, db: Session) -> str:
    """Run all configured judge models against one result and aggregate.

    Aggregation: majority vote weighted by confidence.
    Final verdict is written to the TestResult.
    """
    models = _get_judge_models()
    records = []
    for model in models:
        try:
            rec = judge_result_single(result, case, db, model)
            records.append(rec)
        except Exception as e:
            logger.warning("[JudgePanel] Judge %s failed for result %s: %s", model, result.id, e)

    if not records:
        result.status = "fail"
        result.failure_reason = "All judges failed to produce a verdict"
        db.commit()
        return "fail"

    pass_weight = sum(r.confidence for r in records if r.verdict == "pass")
    fail_weight = sum(r.confidence for r in records if r.verdict == "fail")
    final_verdict = "pass" if pass_weight > fail_weight else "fail"

    result.status = final_verdict
    if final_verdict == "fail":
        fail_reasons = [r.reasoning for r in records if r.verdict == "fail"]
        result.failure_reason = " | ".join(fail_reasons[:3])
    result.actual_topic = "matched" if all(r.scores.get("topic_match", True) for r in records) else "mismatched"
    db.commit()

    if len(models) > 1:
        logger.info(
            "[JudgePanel] Aggregated %d judges: pass=%.2f fail=%.2f → %s",
            len(records), pass_weight, fail_weight, final_verdict,
        )
    return final_verdict


def judge_all_results(results: List[TestResult], db: Session) -> List[str]:
    """Judge every result in the list using the full panel."""
    verdicts = []
    for result in results:
        case = db.query(GeneratedCase).get(result.case_id)
        if not case:
            continue
        v = judge_result(result, case, db)
        verdicts.append(v)
    logger.info("[JudgePanel] Judged %d results", len(verdicts))
    return verdicts
