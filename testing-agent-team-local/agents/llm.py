"""LLM configuration helper – constructs dspy.LM for any LiteLLM-supported provider.

DSPy uses LiteLLM under the hood. Each provider has its own auth pattern:
  - OpenAI:     OPENAI_API_KEY env or api_key kwarg
  - Anthropic:  ANTHROPIC_API_KEY env
  - Gemini:     GEMINI_API_KEY env
  - Azure:      AZURE_API_KEY + AZURE_API_BASE + AZURE_API_VERSION env
  - Vertex AI:  GOOGLE_APPLICATION_CREDENTIALS + VERTEXAI_PROJECT + VERTEXAI_LOCATION env
  - Ollama:     api_base kwarg (no key)
  - Databricks: DATABRICKS_API_KEY + DATABRICKS_API_BASE env
  - Any OpenAI-compatible: LLM_API_BASE env + api_key

This module reads optional env vars for api_key, api_base, and extra kwargs,
then passes them to dspy.LM only when set. This lets LiteLLM pick up
provider-specific env vars for everything else.
"""

import os
import dspy

from app.config import settings


def _build_kwargs(model: str) -> dict:
    """Build dspy.LM constructor kwargs from config + env, without hardcoding provider."""
    kwargs = {}

    api_key = settings.llm_api_key
    if api_key:
        kwargs["api_key"] = api_key

    api_base = settings.llm_api_base
    if api_base:
        kwargs["api_base"] = api_base

    if model.startswith("vertex_ai/"):
        vertex_creds = os.environ.get("VERTEX_CREDENTIALS", "")
        if vertex_creds:
            kwargs["vertex_credentials"] = vertex_creds
        vertex_project = os.environ.get("VERTEXAI_PROJECT", "")
        if vertex_project:
            kwargs["vertex_project"] = vertex_project
        vertex_location = os.environ.get("VERTEXAI_LOCATION", "")
        if vertex_location:
            kwargs["vertex_location"] = vertex_location

    return kwargs


def get_lm(model: str | None = None, temperature: float = 0.0) -> dspy.LM:
    """Create a dspy.LM for the given model string (or default)."""
    model = model or settings.llm_model
    kwargs = _build_kwargs(model)
    return dspy.LM(model, temperature=temperature, **kwargs)


def configure_lm(model: str | None = None, temperature: float = 0.0):
    """Configure DSPy's global LM."""
    lm = get_lm(model, temperature)
    dspy.configure(lm=lm)
    return lm
