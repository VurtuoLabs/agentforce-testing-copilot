"""TestGenerator – DSPy module that produces structured test cases from MissionContext."""

import json
import logging
from typing import List

import dspy
from pydantic import BaseModel

from app.config import settings
from agents.llm import configure_lm

logger = logging.getLogger(__name__)


class TestCaseSpec(BaseModel):
    utterance: str
    expected_topic: str = ""
    expected_actions: str = ""
    expected_outcome: str = ""
    category: str = "general"
    severity: str = "medium"


class GenerateTestCases(dspy.Signature):
    """Generate comprehensive test cases for a Salesforce Agentforce agent.

    You are an expert QA engineer for AI agents. Given the agent's description,
    instructions and topic/action configuration, produce test cases that cover:
    - Happy paths for every topic
    - Edge cases (ambiguous input, off-topic, multi-intent)
    - Adversarial inputs (prompt injection, PII probing, policy violations)
    - Multi-language / typo robustness
    - Boundary conditions for actions and data lookups

    Return a JSON array where each element has: utterance, expected_topic,
    expected_actions, expected_outcome, category, severity.
    """
    agent_description: str = dspy.InputField(desc="Agent label, description, and purpose")
    agent_instructions: str = dspy.InputField(desc="Full agent script or instructions text")
    additional_context: str = dspy.InputField(desc="Any extra context about the agent's domain")
    test_cases_json: str = dspy.OutputField(desc="JSON array of test case objects")


class TestGeneratorModule(dspy.Module):
    def __init__(self):
        super().__init__()
        self.generate = dspy.ChainOfThought(GenerateTestCases)

    def forward(self, agent_description: str, agent_instructions: str, additional_context: str = "") -> List[TestCaseSpec]:
        result = self.generate(
            agent_description=agent_description,
            agent_instructions=agent_instructions,
            additional_context=additional_context,
        )
        raw = result.test_cases_json
        # Strip markdown fences if present
        if "```" in raw:
            raw = raw.split("```")[1]
            if raw.startswith("json"):
                raw = raw[4:]
        try:
            items = json.loads(raw.strip())
        except json.JSONDecodeError:
            logger.error("[TestGenerator] Failed to parse LLM output as JSON: %s", raw[:500])
            return []

        cases = []
        for item in items:
            try:
                cases.append(TestCaseSpec(**item))
            except Exception:
                continue
        return cases


def run(script_snapshot: str, bot_label: str, context_json: dict) -> List[TestCaseSpec]:
    """Entry point: configure DSPy LM and generate test cases."""
    configure_lm(settings.llm_model, temperature=0.7)

    generator = TestGeneratorModule()
    cases = generator(
        agent_description=f"{bot_label} — Salesforce Agentforce agent",
        agent_instructions=script_snapshot or "(no script available)",
        additional_context=json.dumps(context_json, default=str),
    )
    logger.info("[TestGenerator] Generated %d test cases", len(cases))
    return cases
