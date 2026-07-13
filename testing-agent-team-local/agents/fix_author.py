"""FixAuthor – DSPy module that proposes an updated Agent Script from failure clusters."""

import json
import logging

import dspy

from app.config import settings
from agents.llm import configure_lm

logger = logging.getLogger(__name__)


class ProposeAgentScriptFix(dspy.Signature):
    """You are an expert Salesforce Agentforce developer. Given the current Agent Script
    and a summary of test failures (utterance, expected vs actual, failure reason),
    produce an updated Agent Script that fixes the identified issues.

    Rules:
    - Preserve the overall structure and working parts of the script.
    - Only modify sections that address the reported failures.
    - Do not remove existing topics or actions unless they are clearly wrong.
    - Add or refine instructions, guardrails, and topic routing as needed.
    - Output the COMPLETE updated Agent Script (not a diff).
    """
    current_script: str = dspy.InputField(desc="The current Agent Script content")
    failure_summary: str = dspy.InputField(desc="JSON summary of test failures with utterances, expected outcomes, and actual responses")
    agent_context: str = dspy.InputField(desc="Agent name, label, and any additional context")
    updated_script: str = dspy.OutputField(desc="The complete updated Agent Script")
    diff_summary: str = dspy.OutputField(desc="Brief summary of what changed and why")


class FixAuthorModule(dspy.Module):
    def __init__(self):
        super().__init__()
        self.propose = dspy.ChainOfThought(ProposeAgentScriptFix)

    def forward(self, current_script: str, failure_summary: str, agent_context: str) -> dict:
        result = self.propose(
            current_script=current_script,
            failure_summary=failure_summary,
            agent_context=agent_context,
        )
        script = result.updated_script
        if "```" in script:
            parts = script.split("```")
            if len(parts) >= 3:
                inner = parts[1]
                for prefix in ("yaml", "agent", "agentscript"):
                    if inner.startswith(prefix):
                        inner = inner[len(prefix):]
                script = inner.strip()
        return {
            "proposed_script": script,
            "diff_summary": result.diff_summary,
        }


def build_failure_summary(results_with_cases: list[dict]) -> str:
    """Build a JSON summary of failures for the DSPy prompt."""
    failures = []
    for item in results_with_cases:
        if item.get("status") == "fail":
            failures.append({
                "utterance": item.get("utterance", ""),
                "expected_topic": item.get("expected_topic", ""),
                "expected_actions": item.get("expected_actions", ""),
                "expected_outcome": item.get("expected_outcome", ""),
                "actual_response": item.get("actual_response", "")[:500],
                "failure_reason": item.get("failure_reason", ""),
            })
    return json.dumps(failures, indent=2)


def run(current_script: str, failure_summary: str, agent_context: str) -> dict:
    """Entry point: configure DSPy and generate fix."""
    configure_lm(settings.llm_model_fix, temperature=0.3)

    author = FixAuthorModule()
    result = author(
        current_script=current_script or "(empty script)",
        failure_summary=failure_summary,
        agent_context=agent_context,
    )
    logger.info("[FixAuthor] Proposed fix (%d chars): %s", len(result["proposed_script"]), result["diff_summary"][:200])
    return result
