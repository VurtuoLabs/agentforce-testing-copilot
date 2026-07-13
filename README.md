# Agentforce Testing Copilot (AFTC)

## Overview

Agentforce Testing Copilot (AFTC) is an AI-driven testing platform for Salesforce Agentforce agents. It discovers an org's deployed agents, generates test cases across multiple categories (functional, safety, jailbreak, PII, etc.), executes them against the Agentforce Agent API and/or real browser channels, evaluates responses with LLM judges, proposes and safety-gates fixes, and can deploy those fixes back to the org — closing the loop from "agent is broken" to "agent is fixed and retested" with minimal human intervention.

The system is for Salesforce teams (admins, agent builders, QA engineers) who need repeatable, automated quality and safety testing for Agentforce bots instead of manual conversation-by-conversation QA.

This repository is a **multi-service monorepo**: a native Salesforce DX package at the root, plus two independently deployable Heroku services that extend it with capabilities the Salesforce platform can't provide on its own (long-running autonomous orchestration, headless browser automation).

## Listing Metadata

- **Industries:** Cross-industry
- **Horizontal Product:** Developer Tools / Testing & QA
- **Business Need:** Automated functional, safety, jailbreak, and PII testing for Agentforce agents, with LLM-judged evaluation and safety-gated autopilot fixing
- **Requires:** Salesforce org with Agentforce agents deployed; Node.js (`visual-test-service`); Python (`testing-agent-team`); Heroku or equivalent hosting for the two standalone services
- **Compatible With:** Agentforce Agent API; Agentforce browser channels
- **Salesforce Editions:** Any edition with Agentforce enabled

**App Details**
- Version: tracked via git history (no separate release versioning)
- Package Contents: `force-app/` Salesforce DX package — 21 custom objects, 9 custom tabs, 28 Lightning Web Components (current repo state)
- Languages: English

**Security:** Not applicable — internal multi-service toolkit, not listed on AppExchange. See the root README's [Security & what not to commit](../README.md#security--what-not-to-commit) section.

## Repository Layout

```
Agentforce Testing Copilot/
├── force-app/                    # Salesforce DX package — the core AFTC app (see below)
├── manifest/package.xml          # Metadata API manifest
├── config/project-scratch-def.json
├── scripts/                      # Sample apex/soql scripts (hello.apex, account.soql)
├── data/                         # Sample data (AFTC_LLM_Model__c.csv)
├── docs/
│   ├── PROJECT_TRACKER.md        # Epic/story/task tracker for the Salesforce package
│   ├── epics/AFTC-E001..E014     # Per-epic detail docs
│   ├── DEEP_RESEARCH_REPORT.md
│   └── agent deployment issues.md
├── testing-agent-team/           # Heroku service: autonomous multi-agent testing pipeline
├── testing-agent-team-local/     # Near-duplicate of testing-agent-team for local-first dev (see below)
├── visual-test-service/          # Heroku service: Playwright browser automation for visual/UI testing
├── sfdx-project.json             # Salesforce DX project config (source API v65.0)
├── package.json                  # Root: LWC Jest tests, ESLint, Prettier, Husky pre-commit hooks
└── jest.config.js / eslint.config.js / .prettierrc / .husky/
```

## How the pieces fit together

**`force-app/`** is the real product: a Salesforce DX package (project name in `sfdx-project.json`: *"Agentforce Testing Copilot Nexus AI"*, `sourceApiVersion: 65.0`) deployed straight into the org. It is not boilerplate — it contains, among other things:

- **50 production Apex classes + 15 test classes** implementing agent discovery/metadata parsing, AI test generation, batch test execution (`TestGenBatch`, `TestExecBatch`, `TestExecutionService`), LLM-based judging (`LLMJudgeTestSuiteBatch`, `LLMTestEvaluationService`), root-cause summarization, PII detection, Agent Script formatting/deployment (`AgentScriptDeployService`, `AgentScriptDeployPollQueueable`), and an autonomous "autopilot" fix loop (`AutopilotContextServiceTest`, `AutopilotPersistenceServiceTest`).
- **27 Lightning Web Components** under `force-app/main/default/lwc/` — an in-org dashboard (`aftcDashboard`), agent explorer, test generator/runner, LLM judge and multi-LLM review UIs, diff viewer, cost optimizer, PII shield, script recommender/viewer, and shared chart/status/utility components.
- **4 Named Credentials**: `AFTC_Anthropic`, `AFTC_OpenAI`, `AFTC_GoogleAI` (direct LLM provider callouts from Apex) and **`AFTC_Visual_Test_Service`**, whose endpoint is the deployed `visual-test-service` Heroku app URL — this is the literal integration point between the Salesforce package and that service.
- A **Custom Metadata Type** (`AFTC_Config__mdt`, record `Visual_Test_Service`) that also stores the visual test service's public URL, used to build "View Results" links in the UI.
- 19 custom objects, a platform event (`AFTC_Progress__e`, published when async work like visual runs or deploys completes, driving real-time UI updates), permission sets, flexipages, layouts, tabs, and an `AFTC` Lightning App.

**`visual-test-service/`** is a standalone Node/Playwright service invoked *by* `force-app/` (via the `AFTC_Visual_Test_Service` Named Credential) to run headless-browser conversations against live agent channels (Messaging for Web, Experience Cloud, generic chat, Copilot sidebar) and push pass/fail results back into Salesforce via a REST callback that publishes `AFTC_Progress__e` events.

**`testing-agent-team/`** and **`testing-agent-team-local/`** are a separate, self-contained multi-agent orchestration system (FastAPI + RQ + Postgres + Redis) that runs the full discover → generate → execute → judge → fix → safety-gate → deploy → retest loop autonomously against any org via the standard Agent API and Metadata API — it does **not** require the `force-app/` package to be installed. It reuses the same Node/Playwright approach as `visual-test-service` for its own optional visual-test mode (spawned as a local subprocess, not called over HTTP).

In short: `force-app/` is the in-org product surface (dashboard + Apex automation an admin installs and runs from Salesforce), `visual-test-service` is a helper microservice `force-app/` calls out to for browser-based checks, and `testing-agent-team`(`-local`) is an independent, heavier autonomous pipeline that talks to any Salesforce org directly over public APIs, with no dependency on the AFTC managed metadata.

## Services index

| Service | What it does | README |
|---|---|---|
| `force-app/` (root Salesforce DX package) | In-org Agentforce testing product: Apex services, LWC dashboard, Named Credentials, custom objects/metadata, permission sets. Deployed with standard `sf project deploy` commands. | This file (no separate README; see `docs/PROJECT_TRACKER.md` and `docs/epics/` for build status) |
| [`testing-agent-team/`](testing-agent-team/README.md) | Heroku-hosted autonomous multi-agent pipeline (FastAPI + RQ workers) that runs one-click, end-to-end Agentforce testing missions — generation, execution, judging, fix authoring, safety gating, and metadata deploy — against any org via standard Salesforce APIs. Production/canonical variant (ships a committed `package-lock.json`). | [testing-agent-team/README.md](testing-agent-team/README.md) |
| [`testing-agent-team-local/`](testing-agent-team-local/README.md) | Byte-for-byte identical codebase to `testing-agent-team`, intended as the local-development working copy (no committed lockfile). See that service's README for the exact relationship. | [testing-agent-team-local/README.md](testing-agent-team-local/README.md) |
| [`visual-test-service/`](visual-test-service/README.md) | Heroku-hosted Node/Playwright service that drives headless-browser tests against Agentforce channels (Messaging for Web, Experience Cloud, etc.) and reports results back to Salesforce. Called by `force-app/` via the `AFTC_Visual_Test_Service` Named Credential, and reused as a local dependency by `testing-agent-team`. | [visual-test-service/README.md](visual-test-service/README.md) |

## Getting started

Each piece has its own setup path:

1. **Salesforce package (`force-app/`)** — standard Salesforce DX flow:
   ```bash
   npm install                                   # root devDependencies: eslint, prettier, jest, husky
   sf org login web -a <your-org-alias>           # or create a scratch org via config/project-scratch-def.json
   sf project deploy start --source-dir force-app
   ```
   After deploying, edit the `AFTC_Visual_Test_Service` Named Credential endpoint and the `AFTC_Config__mdt` `Visual_Test_Service` record to point at your own deployed `visual-test-service` URL (they ship pointing at a specific Heroku app instance).

2. **`visual-test-service/`** — deploy to Heroku first (or run locally with `npm start`); see its README.
3. **`testing-agent-team/`** (or `-local`) — deploy to Heroku (`./scripts/heroku-bootstrap.sh`) or run locally with `uvicorn` + `rq worker`; see its README.

## Repo-root tooling

The root `package.json` ("salesforce-app") wires up LWC unit testing and code quality for `force-app/`:

- `npm run test:unit` — runs `sfdx-lwc-jest` (Jest config in `jest.config.js`)
- `npm run lint` — ESLint over `aura`/`lwc` JS (`eslint.config.js`)
- `npm run prettier` / `prettier:verify` — Prettier, including `prettier-plugin-apex` and `@prettier/plugin-xml` for `.cls`/`.xml` files
- Husky pre-commit hook (`.husky/pre-commit`) runs `lint-staged` (Prettier + ESLint + `sfdx-lwc-jest --bail --findRelatedTests` on staged files)

## License

MIT License — see [LICENSE](LICENSE). Applies to the root `force-app/` package and all three services (`testing-agent-team`, `testing-agent-team-local`, `visual-test-service`).
