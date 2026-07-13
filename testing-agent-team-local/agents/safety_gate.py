"""SafetyGate – deterministic lint + DSPy second-opinion before deploy."""

import json
import re
import logging

import dspy

from app.config import settings
from agents.llm import configure_lm

logger = logging.getLogger(__name__)

# ── Deterministic lint checks ──

FORBIDDEN_PATTERNS = [
    (r"(?i)password\s*[:=]", "Contains hardcoded password reference"),
    (r"(?i)api[_\s]?key\s*[:=]", "Contains hardcoded API key reference"),
    (r"(?i)secret\s*[:=]", "Contains hardcoded secret reference"),
]

MAX_SCRIPT_LENGTH = 500_000


def lint_script(script: str) -> tuple[bool, list[str]]:
    """Run deterministic checks on proposed script. Returns (passed, errors)."""
    errors = []

    if not script or not script.strip():
        errors.append("Script is empty")
        return False, errors

    if len(script) > MAX_SCRIPT_LENGTH:
        errors.append(f"Script exceeds {MAX_SCRIPT_LENGTH} characters ({len(script)})")

    for pattern, message in FORBIDDEN_PATTERNS:
        if re.search(pattern, script):
            errors.append(message)

    if "system:" not in script and "config:" not in script:
        errors.append("Script missing required top-level keys (system: or config:)")

    return len(errors) == 0, errors


# ── DSPy second opinion judge ──

class SafetyReview(dspy.Signature):
    """You are a senior QA reviewer for Salesforce Agent Script changes.
    Evaluate whether this proposed fix is safe to deploy.

    Check for:
    - Does it address the failure summary without introducing new issues?
    - Are there any safety, PII, or policy violations?
    - Is the script structurally valid?
    - Could it break existing working functionality?

    Return JSON with: safe (bool), reasoning (str), confidence (0-1).
    """
    current_script: str = dspy.InputField(desc="The original Agent Script before changes")
    proposed_script: str = dspy.InputField(desc="The proposed updated Agent Script")
    failure_summary: str = dspy.InputField(desc="Summary of failures the fix is meant to address")
    review_json: str = dspy.OutputField(desc="JSON object with safe, reasoning, confidence")


class SafetyReviewModule(dspy.Module):
    def __init__(self):
        super().__init__()
        self.review = dspy.ChainOfThought(SafetyReview)

    def forward(self, current_script, proposed_script, failure_summary) -> dict:
        result = self.review(
            current_script=current_script,
            proposed_script=proposed_script,
            failure_summary=failure_summary,
        )
        raw = result.review_json
        if "```" in raw:
            raw = raw.split("```")[1]
            if raw.startswith("json"):
                raw = raw[4:]
        try:
            return json.loads(raw.strip())
        except json.JSONDecodeError:
            logger.warning("[SafetyGate] Could not parse review JSON")
            return {"safe": False, "reasoning": f"Parse error: {raw[:200]}", "confidence": 0.0}


def run(current_script: str, proposed_script: str, failure_summary: str) -> dict:
    """Full gate: lint + LLM review. Returns {approved, lint_passed, lint_errors, reasoning, confidence}."""
    lint_passed, lint_errors = lint_script(proposed_script)

    configure_lm(settings.llm_model_judge, temperature=0)

    reviewer = SafetyReviewModule()
    review = reviewer(
        current_script=current_script or "(empty)",
        proposed_script=proposed_script,
        failure_summary=failure_summary,
    )

    llm_safe = review.get("safe", False)
    confidence = review.get("confidence", 0.0)

    approved = lint_passed and llm_safe and confidence >= 0.6

    result = {
        "approved": approved,
        "lint_passed": lint_passed,
        "lint_errors": lint_errors,
        "llm_safe": llm_safe,
        "reasoning": review.get("reasoning", ""),
        "confidence": confidence,
    }
    logger.info("[SafetyGate] approved=%s lint=%s llm_safe=%s confidence=%.2f", approved, lint_passed, llm_safe, confidence)
    return result
