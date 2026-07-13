from pydantic import AliasChoices, Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
        case_sensitive=False,
    )

    # Explicit Heroku names — avoids relying on snake_case ↔ env mapping alone.
    database_url: str = Field(
        default="postgresql://localhost:5432/agent_test_team",
        validation_alias=AliasChoices("DATABASE_URL", "database_url"),
    )
    redis_url: str = Field(
        default="redis://localhost:6379/0",
        validation_alias=AliasChoices("REDIS_URL", "redis_url"),
    )

    @field_validator("database_url", mode="before")
    @classmethod
    def _heroku_postgres_url(cls, v: str) -> str:
        if isinstance(v, str) and v.startswith("postgres://"):
            return v.replace("postgres://", "postgresql://", 1)
        return v

    sf_client_id: str = ""
    sf_client_secret: str = ""
    sf_callback_url: str = "http://localhost:8000/auth/callback"
    sf_login_url: str = "https://login.salesforce.com"

    encryption_key: str = ""

    # LLM — provider-agnostic. Model strings follow LiteLLM convention:
    #   openai/gpt-4o, anthropic/claude-sonnet-4-5-20250929, gemini/gemini-2.5-pro,
    #   vertex_ai/gemini-2.0-flash, ollama_chat/llama3.2, databricks/..., etc.
    # Set provider-specific env vars (OPENAI_API_KEY, ANTHROPIC_API_KEY, GEMINI_API_KEY,
    # AZURE_API_KEY, GOOGLE_APPLICATION_CREDENTIALS, etc.) and LiteLLM picks them up.
    llm_api_key: str = ""
    llm_api_base: str = ""
    llm_model: str = "openai/gpt-4o-mini"
    llm_model_judge: str = "openai/gpt-4o"
    llm_model_fix: str = "openai/gpt-4o"
    llm_judge_models: str = ""  # comma-separated for multi-judge panel, e.g. "openai/gpt-4o,anthropic/claude-sonnet-4-5-20250929"

    max_iterations: int = 5
    agent_api_name: str = ""
    agent_api_concurrency: int = 5
    sf_api_version: str = "66.0"

    # In-process Playwright (Node runner under playwright_runner/). Empty = resolve default path next to app.
    playwright_runner_dir: str = ""
    # Default public URL with embedded agent (MIAW / Experience Cloud). Missions may override per run.
    visual_channel_url: str = ""

    dry_run: bool = False


settings = Settings()
