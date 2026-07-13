# Testing Agent Team

## Overview

Testing Agent Team is a Heroku-hosted, autonomous multi-agent pipeline for testing Agentforce agents. After a one-time Salesforce OAuth connection, a single "Run" click drives an end-to-end mission: fetch org context → generate test cases with DSPy → execute them against the Agentforce Agent API (or a real browser via Playwright) → evaluate responses with a multi-judge LLM panel → author fixes for failures → pass fixes through a safety gate → deploy accepted fixes via the Metadata API → retest. It is built for Salesforce teams who want continuous, hands-off regression and safety testing of Agentforce bots without needing the AFTC managed package installed in the target org.

It has **no dependency on `force-app/`** (the AFTC Salesforce package elsewhere in this repo) — it talks to any org using only standard Salesforce APIs (OAuth, Agent API, Metadata API) plus any LLM provider supported by DSPy/LiteLLM (OpenAI, Anthropic, Gemini, Vertex AI, Azure, Ollama, Databricks, etc.).

This service is considered the **canonical / production copy** in this repository. `../testing-agent-team-local/` is a byte-for-byte identical codebase (same `agents/`, `app/`, `salesforce/`, `worker/`, config files) intended as the local-development working copy — it omits the committed `playwright_runner/package-lock.json` that this directory ships. If you are deploying to Heroku or treating this as the source of truth, use this directory; if you are iterating locally and expect to eventually diverge or want a separate lockfile-free sandbox, see `testing-agent-team-local/README.md`. Because the two are currently identical, everything below applies equally to both unless otherwise noted.

## Architecture

```
Salesforce OAuth (Web Server flow) ─┐
                                     ▼
                        FastAPI web app (app/main.py)
                                     │
                       ┌─────────────┴─────────────┐
                       ▼                            ▼
              lead.py (orchestrator          RQ job queue (Redis)
              state machine: dry-run/stop)          │
                       │                             ▼
                       │                   worker/tasks.py → RQ worker process
                       ▼
     context_agent → test_generator → runner_pool → judge_panel → fix_author → safety_gate → deploy_bot
     (fetch org      (DSPy test gen)  (Agent API or   (multi-LLM   (DSPy fix    (lint + DSPy  (two-phase
      metadata)                        Playwright,     judge panel  proposal)    2nd opinion)   Metadata API
                                        rate-limited)   + voting)                               deploy)
```

- **`app/`** — FastAPI web application: Pydantic settings (`config.py`), SQLAlchemy models/engine (`models.py`, `database.py`), the single-page UI (`templates/index.html`), and all HTTP/API routes (`main.py`).
- **`salesforce/`** — all direct Salesforce integration: `auth.py` (OAuth 2.0 Web Server flow), `client.py` (HTTP client with token refresh, at-rest encryption, PATCH support), `agent_api.py` (Agent API sessions/messages), `metadata_api.py` (two-phase deploy/poll/activate/retrieve, mirroring the BotVersion-draft-then-AiAuthoringBundle-deploy flow used by Agent Script tooling).
- **`agents/`** — the pipeline stages: `lead.py` (state machine orchestrator supporting dry-run and graceful stop), `llm.py` (provider-agnostic DSPy LM factory), `context_agent.py`, `test_generator.py`, `runner_pool.py` (rate-limited Agent API execution, one RQ job per test case), `rate_limiter.py` (Redis token bucket to avoid Salesforce API 429s), `judge_panel.py` (multi-judge evaluation with weighted confidence aggregation), `fix_author.py`, `safety_gate.py` (lint + DSPy second opinion before any deploy), `deploy_bot.py` (two-phase Metadata API deploy + activation), and `visual_runner.py` (optional subprocess Playwright execution).
- **`worker/`** — `rq_worker.py` (RQ worker entry point) and `tasks.py` (job function definitions consumed by the worker).
- **`playwright_runner/`** — a Node + Playwright CLI (`run-cli.js`) that `visual_runner.py` spawns as a subprocess for visual/browser-based test execution. This reuses the same Playwright approach as the sibling `visual-test-service/`, but is invoked locally as a subprocess rather than called over HTTP.
- **`alembic/`** — SQLAlchemy schema migrations (`alembic.ini` + `alembic/env.py`, migration scripts).

## Features / Capabilities

- **One-click mission** — connect a Salesforce org once via OAuth, then press "Run"; the rest is autonomous.
- **Two-phase Metadata deploy** — creates a `BotVersion` draft, then deploys the `AiAuthoringBundle` (mirrors the standard Agent Script deploy flow).
- **Multi-judge panel** — configure multiple LLM models for cross-model evaluation with weighted confidence aggregation.
- **Any LLM provider** — model strings + env vars follow LiteLLM conventions; no hardcoded provider.
- **Rate-limited execution** — Redis token bucket protects against Salesforce API 429s.
- **Distributed workers** — per-test-case RQ jobs, scalable across multiple Heroku dynos.
- **Dry-run mode** — run generate + judge + fix + gate without ever deploying to the org.
- **Stop mission** — graceful halt via API call or UI button mid-run.
- **Alembic migrations** — production-ready schema management.
- **Visual (Playwright) or Agent API execution** — per-mission `execution_mode`: `agent_api` (default, calls the Agentforce Agent API directly) or `visual` (batched real-browser run against a `visual_channel_url`, via the local `playwright_runner`).

## Prerequisites

- Python `3.12.8` (see `runtime.txt`)
- Node.js `20.x` (see `package.json` `engines`) — required only for the optional visual/Playwright execution mode
- PostgreSQL (local or Heroku Postgres add-on)
- Redis (local or Heroku Redis add-on)
- A Salesforce Connected App (OAuth Web Server flow) with an Agent API–enabled agent in the target org
- API keys for at least one LLM provider supported by DSPy/LiteLLM

Python dependencies (`requirements.txt`):

| Package | Version constraint |
|---|---|
| fastapi | >=0.115.0 |
| uvicorn[standard] | >=0.32.0 |
| jinja2 | >=3.1.4 |
| sqlalchemy | >=2.0.36 |
| psycopg2-binary | >=2.9.10 |
| alembic | >=1.14.0 |
| redis | >=5.2.0 |
| rq | >=1.16.0 |
| httpx | >=0.28.0 |
| cryptography | >=44.0.0 |
| python-dotenv | >=1.0.1 |
| dspy | >=2.5.0 |
| pydantic | >=2.10.0 |
| pydantic-settings | >=2.7.0 |

## Installation / Setup

### Local

```bash
cd testing-agent-team
cp .env.example .env                        # fill in all values — see Configuration
pip install -r requirements.txt
cd playwright_runner && npm ci && cd ..      # optional: only needed for visual/MIAW tests

# Start Postgres + Redis locally (e.g. via Homebrew services or Docker), then:
uvicorn app.main:app --reload                # web process
rq worker default cases                      # worker process, run in a separate terminal
```

### Heroku

1. Log in: `heroku login` (or set `HEROKU_API_KEY`).
2. From this directory (must be a git repo with a `main` branch):
   ```bash
   ./scripts/heroku-bootstrap.sh your-unique-app-name
   ```
   This uses `app.json`: Node buildpack first, then Python; Postgres + Redis add-ons; `web` and `worker` dynos each scaled to 1.
3. Set config vars from `.env.example` — especially `SF_CALLBACK_URL` (`https://<app>.herokuapp.com/auth/callback`), `ENCRYPTION_KEY`, Salesforce Connected App credentials, and your chosen LLM provider key(s).

The root `package.json`'s `heroku-postbuild` script runs `PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm ci` inside `playwright_runner/` so the slug builds without downloading Chromium by default. Enabling **visual/Playwright** execution on Heroku needs extra system libraries or a Playwright-oriented buildpack; **Agent API** mode works without any of that.

Schema is created on **web dyno startup** via `init_db()` (guarded by a Postgres advisory lock against concurrent `create_all()`) until Alembic migrations are fully adopted; at that point add a `release: alembic upgrade head` line to `Procfile`.

## Configuration

Environment variables, from `.env.example`:

| Variable | Purpose |
|---|---|
| `DATABASE_URL` | Postgres connection string. Heroku sets this automatically via the Postgres add-on; local default shown is `postgresql://localhost:5432/agent_test_team` |
| `REDIS_URL` | Redis connection string. Heroku sets this automatically via the Redis add-on (uses `rediss://` / TLS in production — cert verification is disabled only for `rediss://` to accept Heroku's chain) |
| `SF_CLIENT_ID` | Salesforce Connected App Consumer Key — `<your_connected_app_consumer_key>` |
| `SF_CLIENT_SECRET` | Salesforce Connected App Consumer Secret — `<your_connected_app_consumer_secret>` |
| `SF_CALLBACK_URL` | OAuth redirect URL, e.g. `https://your-heroku-app.herokuapp.com/auth/callback` |
| `SF_LOGIN_URL` | Salesforce login URL (`https://login.salesforce.com` for production, or a sandbox/My Domain URL) |
| `ENCRYPTION_KEY` | Symmetric key used to encrypt OAuth tokens at rest. Generate with `python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"` — `<generated Fernet key>` |
| `LLM_API_KEY` | Generic LLM API key, used when set (e.g. an OpenAI or Anthropic key) — `<your LLM provider API key>` |
| `LLM_API_BASE` | Base URL override for OpenAI-compatible endpoints or Ollama — `<your OpenAI-compatible endpoint>` |
| `LLM_MODEL` | Default generation model as a LiteLLM model string (e.g. `openai/gpt-4o-mini`) |
| `LLM_MODEL_JUDGE` | Model used for judging (e.g. `openai/gpt-4o`) |
| `LLM_MODEL_FIX` | Model used for fix authoring (e.g. `openai/gpt-4o`) |
| `LLM_JUDGE_MODELS` | Comma-separated list of models for multi-judge mode, e.g. `openai/gpt-4o,anthropic/claude-sonnet-4-5-20250929` |
| `OPENAI_API_KEY` | Provider-specific key, set only if using OpenAI models — `<your OpenAI API key>` |
| `ANTHROPIC_API_KEY` | Provider-specific key, set only if using Anthropic models — `<your Anthropic API key>` |
| `GEMINI_API_KEY` | Provider-specific key, set only if using Gemini models — `<your Gemini API key>` |
| `AZURE_API_KEY` / `AZURE_API_BASE` / `AZURE_API_VERSION` | Azure OpenAI credentials, set only if using Azure-hosted models |
| `GOOGLE_APPLICATION_CREDENTIALS` | Path to a GCP service account JSON file, for Vertex AI — `<path/to/service_account.json>` |
| `VERTEXAI_PROJECT` / `VERTEXAI_LOCATION` | Vertex AI project/region, set only if using Vertex AI |
| `DATABRICKS_API_KEY` / `DATABRICKS_API_BASE` | Databricks model serving credentials, set only if using Databricks-hosted models |
| `MAX_ITERATIONS` | Cap on generate/judge/fix/retest loop iterations per mission (default `5`) |
| `AGENT_API_NAME` | Developer name of the target agent in the org — `<your_agent_developer_name>` |
| `AGENT_API_CONCURRENCY` | Max concurrent Agent API calls (default `5`) |
| `DRY_RUN` | `true`/`false` — run the full pipeline without deploying fixes (default `false`) |
| `PLAYWRIGHT_RUNNER_DIR` | Path to the Playwright runner; leave empty to use `./playwright_runner` next to the app |
| `VISUAL_CHANNEL_URL` | Default public URL for visual runs; individual missions can override this via the UI/API |

Notes: the Salesforce Internal AI Model Gateway (for Salesforce employees) is documented in `.env.example` as a commented block — set `LLM_API_KEY`, `LLM_API_BASE`, and `LLM_MODEL*` using the `openai/` prefix with gateway model names (e.g. `openai/claude-sonnet-4-5-20250929`); the gateway is OpenAI-compatible and enforces a 50 RPM per-user rate limit with automatic fallback.

## Usage

Start a mission from the UI (`app/templates/index.html`, served at `/`) after completing the one-time Salesforce OAuth connect flow, or drive it via the API:

```bash
# Agent API mode (default)
POST /api/missions?agent_api_name=Your_Agent&execution_mode=agent_api

# Visual (Playwright) mode against a specific channel URL
POST /api/missions?agent_api_name=Your_Agent&execution_mode=visual&visual_channel_url=https%3A%2F%2Fyour-site.com%2Fchat
```

Stop a running mission via the UI's stop button or the corresponding stop API route exposed by `app/main.py`.

Programmatic visual-test helpers (for reuse outside the mission flow): `run_visual_utterance` and `run_visual_cases` in `agents.visual_runner`.

### Visual (Playwright) tests

Visual checks use the same Node + Playwright flow as the sibling `visual-test-service/` (`run-cli.js` driving `visualTestCore` + channel detection) — but here, Python spawns `node` as a local subprocess; nothing calls an external HTTP Playwright service.

- `runner_pool.run_all_cases` runs **all cases for a mission in one browser session** (matching the Node service's batch behavior). `mission.config["visual_timeout_sec"]` caps subprocess wall-clock time (default scales with case count).
- Requires Node 18+ on `PATH` and `playwright_runner/node_modules` installed (`npm ci`). If the runner is missing, visual missions record **error** results with an explicit message; Agent API missions are unaffected.

## Project structure

```
testing-agent-team/
├── Procfile                       # Heroku: web + worker dynos
├── runtime.txt                    # Python version (3.12.8)
├── requirements.txt                # pip dependencies
├── package.json                   # heroku-postbuild: npm ci in playwright_runner/
├── app.json                       # Heroku app manifest (buildpacks, add-ons, formation)
├── .env.example                   # All environment variables
├── alembic.ini                    # DB migration config
├── alembic/                       # Alembic env + migration versions
├── app/
│   ├── config.py                  # Pydantic settings from env
│   ├── database.py                # SQLAlchemy engine + session (+ advisory lock init)
│   ├── models.py                  # All DB models
│   ├── main.py                    # FastAPI app (single page + API routes)
│   └── templates/index.html       # One-page UI
├── salesforce/
│   ├── client.py                  # HTTP client with refresh + encryption + PATCH
│   ├── auth.py                    # OAuth 2.0 Web Server flow
│   ├── agent_api.py               # Agent API sessions + messages
│   └── metadata_api.py            # Two-phase deploy, poll, activate, retrieve
├── agents/
│   ├── lead.py                    # Orchestrator state machine (dry-run + stop)
│   ├── llm.py                     # Provider-agnostic DSPy LM factory
│   ├── context_agent.py           # Salesforce context fetch
│   ├── test_generator.py          # DSPy test case generation
│   ├── runner_pool.py             # Agent API execution (rate-limited, per-case RQ)
│   ├── rate_limiter.py            # Redis token bucket for SF API
│   ├── judge_panel.py             # Multi-judge evaluation + aggregate vote
│   ├── fix_author.py              # DSPy fix proposal
│   ├── safety_gate.py             # Lint + DSPy second opinion
│   ├── deploy_bot.py              # Two-phase Metadata deploy + activation
│   └── visual_runner.py           # Optional subprocess Playwright (same stack as visual-test-service)
├── playwright_runner/             # Node + Playwright CLI (npm ci + postinstall browsers)
│   ├── run-cli.js
│   ├── package.json / package-lock.json
│   └── src/
├── worker/
│   ├── rq_worker.py                # RQ worker entry point
│   └── tasks.py                    # RQ job entry points
└── scripts/
    └── heroku-bootstrap.sh         # Heroku app creation + deploy helper
```

## Testing

No automated test suite (no `pytest`/`unittest` files, and no `test` script in `package.json` or `requirements.txt`) is present in this service. Validate changes manually: run a `DRY_RUN=true` mission end-to-end locally against a real (or scratch) org, and exercise both `agent_api` and `visual` execution modes if you touch `runner_pool.py` or `visual_runner.py`.

## Deployment

Deployment is to Heroku via `scripts/heroku-bootstrap.sh` (uses `app.json`) or manual `git push heroku main`, as described under Installation / Setup. There is no CI/CD pipeline configured in this repository for this service — deploys are triggered manually. Database schema currently applies via `init_db()` on web dyno boot; move to `release: alembic upgrade head` in `Procfile` once Alembic migrations are the source of truth.

## Troubleshooting

- **Worker logs `Option '--url' requires an argument`**: Postgres/Redis add-ons are missing or `REDIS_URL` is unset. Add Heroku Redis and confirm with `heroku config:get REDIS_URL`.
- **`CERTIFICATE_VERIFY_FAILED` / `self-signed certificate in certificate chain` with `rediss://`**: deploy the current code — Redis clients must go through `app/redis_client.py`, and the worker must run via `python -m worker.rq_worker` (not the bare `rq` CLI).
- **Web dyno crashes on startup with `pg_type_typname_nsp_index` / duplicate `org_connections`**: caused by parallel `create_all()` calls. Deploy the latest `Procfile` (`--workers 1`) and `app/database.py` (which uses a Postgres advisory lock).
- **Visual missions on Heroku fail or are skipped**: Agent API mode works without extra setup; visual/Playwright mode needs additional system libraries or a Playwright-oriented buildpack on top of the default Node+Python buildpacks.
- **Visual runner "missing" errors**: confirm Node 18+ is on `PATH` and `cd playwright_runner && npm ci` has been run so `node_modules` exists.

## Contributing

This is an internal tool. Keep pipeline stages (`agents/*.py`) isolated and testable in dry-run mode before touching `deploy_bot.py` or anything that writes to a real org. Update `.env.example` whenever you add a new configuration variable, and keep this README's Configuration table in sync. Since `testing-agent-team-local/` is currently an exact copy, mirror any change here into that directory (or formalize the relationship, e.g. via a symlink/shared package) rather than letting them silently drift.

## License

MIT License — see [../LICENSE](../LICENSE) (covers the whole Agentforce Testing Copilot repo, including this service).
