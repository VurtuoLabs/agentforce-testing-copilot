# Testing Agent Team (Local)

## Overview

Testing Agent Team is a Heroku-hosted, autonomous multi-agent pipeline for testing Agentforce agents. After a one-time Salesforce OAuth connection, a single "Run" click drives an end-to-end mission: fetch org context → generate test cases with DSPy → execute them against the Agentforce Agent API (or a real browser via Playwright) → evaluate responses with a multi-judge LLM panel → author fixes for failures → pass fixes through a safety gate → deploy accepted fixes via the Metadata API → retest. It is built for Salesforce teams who want continuous, hands-off regression and safety testing of Agentforce bots without needing the AFTC managed package installed in the target org.

It has **no dependency on `force-app/`** (the AFTC Salesforce package elsewhere in this repo) — it talks to any org using only standard Salesforce APIs (OAuth, Agent API, Metadata API) plus any LLM provider supported by DSPy/LiteLLM (OpenAI, Anthropic, Gemini, Vertex AI, Azure, Ollama, Databricks, etc.).

**Relationship to `../testing-agent-team/`:** this directory is, as of this writing, a **byte-for-byte identical copy** of `../testing-agent-team/` — every file under `agents/`, `app/`, `salesforce/`, `worker/`, `alembic/`, `.env.example`, `Procfile`, `requirements.txt`, `runtime.txt`, `app.json`, and `package.json` is unchanged between the two. The only difference on disk is that `testing-agent-team/playwright_runner/` has a committed `package-lock.json`, while this directory's `playwright_runner/` does not. This directory exists as the **local-development working copy** — the intent is that you iterate here without worrying about the committed lockfile drifting, while `../testing-agent-team/` is treated as the canonical/production copy that gets deployed to Heroku. Everything documented below (architecture, features, configuration, usage) is identical to `../testing-agent-team/README.md`; consult that file if this one and the sibling directory ever diverge and you're unsure which is current.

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
- **`salesforce/`** — all direct Salesforce integration: `auth.py` (OAuth 2.0 Web Server flow), `client.py` (HTTP client with token refresh, at-rest encryption, PATCH support), `agent_api.py` (Agent API sessions/messages), `metadata_api.py` (two-phase deploy/poll/activate/retrieve).
- **`agents/`** — the pipeline stages: `lead.py` (state machine orchestrator supporting dry-run and graceful stop), `llm.py` (provider-agnostic DSPy LM factory), `context_agent.py`, `test_generator.py`, `runner_pool.py` (rate-limited Agent API execution, one RQ job per test case), `rate_limiter.py` (Redis token bucket to avoid Salesforce API 429s), `judge_panel.py` (multi-judge evaluation with weighted confidence aggregation), `fix_author.py`, `safety_gate.py` (lint + DSPy second opinion before any deploy), `deploy_bot.py` (two-phase Metadata API deploy + activation), and `visual_runner.py` (optional subprocess Playwright execution).
- **`worker/`** — `rq_worker.py` (RQ worker entry point) and `tasks.py` (job function definitions consumed by the worker).
- **`playwright_runner/`** — a Node + Playwright CLI (`run-cli.js`) that `visual_runner.py` spawns as a subprocess for visual/browser-based test execution, reusing the same approach as the sibling `visual-test-service/` (but invoked locally, not over HTTP).
- **`alembic/`** — SQLAlchemy schema migrations.

## Features / Capabilities

- **One-click mission** — connect a Salesforce org once via OAuth, then press "Run"; the rest is autonomous.
- **Two-phase Metadata deploy** — creates a `BotVersion` draft, then deploys the `AiAuthoringBundle`.
- **Multi-judge panel** — configure multiple LLM models for cross-model evaluation with weighted confidence aggregation.
- **Any LLM provider** — model strings + env vars follow LiteLLM conventions; no hardcoded provider.
- **Rate-limited execution** — Redis token bucket protects against Salesforce API 429s.
- **Distributed workers** — per-test-case RQ jobs, scalable across multiple dynos.
- **Dry-run mode** — run generate + judge + fix + gate without ever deploying to the org.
- **Stop mission** — graceful halt via API call or UI button mid-run.
- **Alembic migrations** — production-ready schema management.
- **Visual (Playwright) or Agent API execution** — per-mission `execution_mode`: `agent_api` (default) or `visual` (batched real-browser run via the local `playwright_runner`).

## Prerequisites

- Python `3.12.8` (see `runtime.txt`)
- Node.js `20.x` (see `package.json` `engines`) — required only for the optional visual/Playwright execution mode
- PostgreSQL (local, or a Postgres add-on if you also deploy this copy)
- Redis (local, or a Redis add-on if you also deploy this copy)
- A Salesforce Connected App (OAuth Web Server flow) with an Agent API–enabled agent in the target org
- API keys for at least one LLM provider supported by DSPy/LiteLLM

Python dependencies (`requirements.txt`, identical to `../testing-agent-team/`):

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

### Local (primary use case for this copy)

```bash
cd testing-agent-team-local
cp .env.example .env                        # fill in all values — see Configuration
pip install -r requirements.txt
cd playwright_runner && npm install && cd .. # no committed lockfile here — use npm install, not npm ci

# Start Postgres + Redis locally (e.g. via Homebrew services or Docker), then:
uvicorn app.main:app --reload                # web process
rq worker default cases                      # worker process, run in a separate terminal
```

Note the one meaningful difference from `../testing-agent-team/`: `playwright_runner/` here has **no `package-lock.json`**, so use `npm install` (which will generate one locally, ignored by `.gitignore` in `playwright_runner/`) rather than `npm ci`, which requires a lockfile to already exist.

### Heroku (if you choose to deploy this copy directly)

The same `app.json` / `Procfile` / `scripts/heroku-bootstrap.sh` setup as `../testing-agent-team/` is present here and works identically:

```bash
heroku login
./scripts/heroku-bootstrap.sh your-unique-app-name
```

In practice, teams following the local/production split documented above should deploy from `../testing-agent-team/` (which has a locked `playwright_runner` dependency tree) rather than from here, to keep production Playwright versions reproducible.

## Configuration

Environment variables, from `.env.example` (identical to `../testing-agent-team/.env.example`):

| Variable | Purpose |
|---|---|
| `DATABASE_URL` | Postgres connection string. Local default shown is `postgresql://localhost:5432/agent_test_team`; a Heroku Postgres add-on would set this automatically |
| `REDIS_URL` | Redis connection string. A Heroku Redis add-on would set this automatically (`rediss://` / TLS in production) |
| `SF_CLIENT_ID` | Salesforce Connected App Consumer Key — `<your_connected_app_consumer_key>` |
| `SF_CLIENT_SECRET` | Salesforce Connected App Consumer Secret — `<your_connected_app_consumer_secret>` |
| `SF_CALLBACK_URL` | OAuth redirect URL, e.g. `https://your-heroku-app.herokuapp.com/auth/callback` (or a local callback URL for local dev) |
| `SF_LOGIN_URL` | Salesforce login URL (`https://login.salesforce.com` for production, or a sandbox/My Domain URL) |
| `ENCRYPTION_KEY` | Symmetric key used to encrypt OAuth tokens at rest. Generate with `python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"` — `<generated Fernet key>` |
| `LLM_API_KEY` | Generic LLM API key, used when set — `<your LLM provider API key>` |
| `LLM_API_BASE` | Base URL override for OpenAI-compatible endpoints or Ollama — `<your OpenAI-compatible endpoint>` |
| `LLM_MODEL` | Default generation model as a LiteLLM model string (e.g. `openai/gpt-4o-mini`) |
| `LLM_MODEL_JUDGE` | Model used for judging (e.g. `openai/gpt-4o`) |
| `LLM_MODEL_FIX` | Model used for fix authoring (e.g. `openai/gpt-4o`) |
| `LLM_JUDGE_MODELS` | Comma-separated list of models for multi-judge mode |
| `OPENAI_API_KEY` | Provider-specific key, if using OpenAI models — `<your OpenAI API key>` |
| `ANTHROPIC_API_KEY` | Provider-specific key, if using Anthropic models — `<your Anthropic API key>` |
| `GEMINI_API_KEY` | Provider-specific key, if using Gemini models — `<your Gemini API key>` |
| `AZURE_API_KEY` / `AZURE_API_BASE` / `AZURE_API_VERSION` | Azure OpenAI credentials, if using Azure-hosted models |
| `GOOGLE_APPLICATION_CREDENTIALS` | Path to a GCP service account JSON file, for Vertex AI — `<path/to/service_account.json>` |
| `VERTEXAI_PROJECT` / `VERTEXAI_LOCATION` | Vertex AI project/region |
| `DATABRICKS_API_KEY` / `DATABRICKS_API_BASE` | Databricks model serving credentials |
| `MAX_ITERATIONS` | Cap on generate/judge/fix/retest loop iterations per mission (default `5`) |
| `AGENT_API_NAME` | Developer name of the target agent in the org — `<your_agent_developer_name>` |
| `AGENT_API_CONCURRENCY` | Max concurrent Agent API calls (default `5`) |
| `DRY_RUN` | `true`/`false` — run the full pipeline without deploying fixes (default `false`) |
| `PLAYWRIGHT_RUNNER_DIR` | Path to the Playwright runner; leave empty to use `./playwright_runner` next to the app |
| `VISUAL_CHANNEL_URL` | Default public URL for visual runs; individual missions can override via UI/API |

The Salesforce Internal AI Model Gateway configuration (for Salesforce employees) is documented as a commented block in `.env.example` — see `../testing-agent-team/README.md` for the exact settings, which apply identically here.

## Usage

Identical to `../testing-agent-team/`. Start a mission from the UI (`app/templates/index.html`) after completing Salesforce OAuth, or via the API:

```bash
# Agent API mode (default)
POST /api/missions?agent_api_name=Your_Agent&execution_mode=agent_api

# Visual (Playwright) mode against a specific channel URL
POST /api/missions?agent_api_name=Your_Agent&execution_mode=visual&visual_channel_url=https%3A%2F%2Fyour-site.com%2Fchat
```

Programmatic visual-test helpers: `run_visual_utterance` / `run_visual_cases` in `agents.visual_runner`.

### Visual (Playwright) tests

Same behavior as `../testing-agent-team/`: `runner_pool.run_all_cases` runs all cases for a mission in one browser session via a spawned `node` subprocess (nothing calls an external HTTP service). Requires Node 18+ on `PATH` and `playwright_runner/node_modules` installed. If the runner is missing, visual missions record **error** results; Agent API missions are unaffected.

## Project structure

```
testing-agent-team-local/
├── Procfile                       # Heroku: web + worker dynos
├── runtime.txt                    # Python version (3.12.8)
├── requirements.txt               # pip dependencies (identical to testing-agent-team/)
├── package.json                   # heroku-postbuild: npm ci in playwright_runner/
├── app.json                       # Heroku app manifest
├── .env.example                   # All environment variables
├── alembic.ini / alembic/         # DB migration config + versions
├── app/                           # FastAPI app (config, database, models, main, templates)
├── salesforce/                    # client, auth, agent_api, metadata_api
├── agents/                        # lead, llm, context_agent, test_generator, runner_pool,
│                                   # rate_limiter, judge_panel, fix_author, safety_gate,
│                                   # deploy_bot, visual_runner
├── playwright_runner/             # Node + Playwright CLI — NO committed package-lock.json
│   ├── run-cli.js
│   ├── package.json
│   └── src/
├── worker/                        # rq_worker.py, tasks.py
└── scripts/
    └── heroku-bootstrap.sh
```

Full per-file annotations are identical to `../testing-agent-team/README.md`'s Project Structure section — refer there for details on any individual file.

## Testing

No automated test suite (no `pytest`/`unittest` files, no `test` script in `package.json` or `requirements.txt`) is present in this service, same as `../testing-agent-team/`. Validate changes manually with `DRY_RUN=true` missions before touching `deploy_bot.py` or anything that writes to a real org.

## Deployment

This copy is intended primarily for local development. If deployed, it uses the same Heroku path as `../testing-agent-team/` (`scripts/heroku-bootstrap.sh`, `app.json`, `Procfile`) — see that service's README for full deployment details and known Heroku troubleshooting steps. There is no CI/CD configured for either copy in this repository.

## Troubleshooting

The same issues and fixes documented in `../testing-agent-team/README.md` apply here (worker `Option '--url' requires an argument`, `rediss://` certificate errors, duplicate `org_connections` on web dyno boot, visual runner missing on Heroku, etc.) — see that file for the full list. One local-specific note:

- **`npm ci` fails in `playwright_runner/`**: this directory has no committed `package-lock.json`. Use `npm install` instead, or generate and commit a lockfile if you want reproducible local installs here.

## Contributing

This directory is meant to be the low-friction local iteration copy of `../testing-agent-team/`. If you make a change here that should ship, port it into `../testing-agent-team/` (and vice versa) — the two are not symlinked or package-shared, so nothing enforces sync automatically. Consider consolidating them (e.g. via a shared package or a symlink for the Python source) if the duplication becomes a maintenance burden.

## License

MIT License — see [../LICENSE](../LICENSE) (covers the whole Agentforce Testing Copilot repo, including this service).
