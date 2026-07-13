# AFTC Visual Test Service

## Overview

The AFTC Visual Test Service is a standalone Node.js/Express/Playwright microservice that runs headless-browser conversations against live Agentforce agent channels — Messaging for Web, Experience Cloud, Copilot sidebar, and generic chat widgets — and reports pass/fail results back to Salesforce. It exists because the Salesforce platform itself cannot drive a real browser: everything that needs actual DOM rendering, widget bootstrapping, and visual/behavioral verification of an embedded chat channel has to happen outside the org.

It is used by two callers in this repository:
- **`force-app/` (root Salesforce DX package)** invokes it over HTTP via the `AFTC_Visual_Test_Service` Named Credential, whose endpoint is set to this service's deployed URL, and whose Heroku URL is also mirrored in the `AFTC_Config__mdt` `Visual_Test_Service` custom metadata record (used to build "View Results" links in the in-org dashboard).
- **`testing-agent-team` / `testing-agent-team-local`** reuse the *same* Node/Playwright approach for their own optional visual test mode, but do so by spawning `playwright_runner`'s `run-cli.js` as a local subprocess — they do not call this HTTP service.

Who it's for: Salesforce teams running AFTC who need visual/functional verification of an agent's actual chat UI (not just raw Agent API request/response pairs).

## Architecture

```
Salesforce org (force-app/)
   │  HTTP callout via AFTC_Visual_Test_Service Named Credential
   ▼
visual-test-service (this service, Node/Express, Heroku)
   │
   ├── src/routes/visualRun.js        # POST endpoint to kick off a visual run (202 Accepted, async)
   ├── src/routes/health.js           # GET /health
   ├── src/services/visualTestCore.js # Orchestrates a batch of test cases in one browser session
   ├── src/services/agentConversation.js # Drives a single conversation turn-by-turn
   ├── src/services/salesforceCallback.js # Pushes results back to Salesforce (or serves them for polling)
   ├── src/channels/                  # One driver per channel type:
   │   ├── channelDetector.js         #   auto-detects which channel a URL/page is
   │   ├── messagingForWeb.js
   │   ├── experienceCloud.js
   │   ├── copilotSidebar.js
   │   ├── genericChat.js
   │   └── baseChannel.js             #   shared browser/page primitives
   ├── src/auth/salesforceAuth.js     # OAuth 2.0 Client Credentials (+ Username-Password fallback)
   └── src/views/resultsViewer.html   # HTML results viewer served at /api/visual-run/{runId}/results
```

**Push vs. poll:** if Salesforce OAuth is configured (`SF_CLIENT_ID`/`SF_CLIENT_SECRET`, or the username/password fallback), the service pushes results back to Salesforce as soon as a run completes, using a `callbackUrl` supplied in the original request; the Apex handler on the receiving end publishes `AFTC_Progress__e` platform events for real-time UI updates. If OAuth is not configured, Salesforce instead polls the `/results` endpoint every 10 seconds until the run finishes.

## Features / Capabilities

- Headless Chromium automation via Playwright, run per-request or batched (all test cases in one browser session)
- Multi-channel support with auto-detection: Messaging for Web, Experience Cloud, Copilot sidebar, generic chat
- Push-based result delivery to Salesforce via OAuth (Client Credentials, with Username-Password fallback for Developer Edition orgs where Client Credentials isn't supported), or pull-based polling when no OAuth is configured
- Browser-based HTML results viewer (pass/fail stats, pass rate, per-test cards with status/latency/failure reason/response text, screenshots, multi-turn detail) at `/api/visual-run/{runId}/results`, or raw JSON via `Accept: application/json`
- `/health` endpoint for uptime checks
- API-key authentication for inbound requests from Salesforce (`API_KEY` env var)

## Prerequisites

- Node.js `>= 18.0.0` (per `package.json` `engines`)
- npm
- [Heroku CLI](https://devcenter.heroku.com/articles/heroku-cli) (for deployment)
- A Salesforce Connected App configured for OAuth 2.0 Client Credentials (or Username-Password for Dev Edition)

Key dependencies (from `package.json`):

| Package | Version |
|---|---|
| express | ^4.21.0 |
| playwright | ^1.49.0 |
| jsforce | ^3.6.0 |
| uuid | ^11.0.0 |
| dotenv | ^16.4.0 |

`postinstall` runs `npx playwright install chromium` automatically on `npm install`.

## Installation / Setup

### Local

```bash
cd visual-test-service
npm install                 # also installs Chromium via postinstall
cp .env.example .env        # fill in values, see Configuration below
npm start                   # node server.js
# or, for auto-restart on change:
npm run dev                 # node --watch server.js
```

### Deploy to Heroku (quick)

```bash
cd visual-test-service
./deploy.sh
```
`deploy.sh` prompts for Heroku login (opens browser), creates the app, configures buildpacks, and deploys. Set config vars before or after, per Configuration below.

### Deploy to Heroku (manual)

```bash
cd visual-test-service
heroku login
heroku create aftc-visual-test-service

# Buildpacks — Playwright must run before Node.js
heroku buildpacks:add -i 1 https://github.com/playwright-community/heroku-playwright-buildpack
heroku buildpacks:add heroku/nodejs

heroku config:set API_KEY=<your-secure-api-key>
heroku config:set SF_LOGIN_URL=https://login.salesforce.com
heroku config:set SF_CLIENT_ID=<your-connected-app-client-id>
heroku config:set SF_CLIENT_SECRET=<your-connected-app-client-secret>

# Optional: reduce slug size to just Chromium
heroku config:set PLAYWRIGHT_BUILDPACK_BROWSERS=chromium

git init   # if not already a git repo
git add .
git commit -m "Deploy visual test service"
git push heroku main
```

### Deploy via Heroku Dashboard

1. [Heroku Dashboard](https://dashboard.heroku.com/) → New → Create new app.
2. Connect to GitHub (push this repo first) or use "Deploy using Heroku CLI".
3. Settings → Buildpacks, add in order: `https://github.com/playwright-community/heroku-playwright-buildpack`, then `heroku/nodejs`.
4. Settings → Config Vars: add all variables from Configuration below.
5. Deploy.

### Connected App setup (OAuth 2.0 Client Credentials)

```bash
sf project deploy start --source-dir force-app/main/default/connectedApps
```
Before deploying, edit `AFTC_Visual_Test_Service.connectedApp-meta.xml` and set `oauthClientCredentialUser` to your integration user's username. That user needs **API Only** permission and access to the REST endpoint that receives test results. After deploying, copy the Consumer Key/Secret into the Heroku config vars `SF_CLIENT_ID`/`SF_CLIENT_SECRET`.

**Developer Edition orgs:** Client Credentials flow is not supported there — use the Username-Password fallback (`SF_USERNAME`/`SF_PASSWORD`, see Troubleshooting).

### Post-deployment wiring back to Salesforce

1. Copy your app URL (e.g. `https://aftc-visual-test-service.herokuapp.com`).
2. Salesforce Setup → Named Credentials → **AFTC Visual Test Service** → edit the Endpoint to your Heroku URL.
3. Salesforce Setup → Custom Metadata Types → **AFTC Config** → Manage Records → **Visual Test Service** → edit Value to your Heroku URL (used for the "View Results" link on test runs).
4. Ensure the org allows callouts to the Heroku domain (Remote Site Settings, or handled automatically by the Named Credential).

## Configuration

Environment variables, from `.env.example`:

| Variable | Purpose |
|---|---|
| `PORT` | Port the Express server listens on (defaults to `3000` in `.env.example`; Heroku overrides via its own `PORT`) |
| `API_KEY` | Shared secret Salesforce must send to authenticate inbound requests to this service — `<your-api-key-for-authenticating-requests-from-salesforce>` |
| `SF_LOGIN_URL` | Salesforce login/My Domain URL used for OAuth (`https://login.salesforce.com` prod, `https://test.salesforce.com` sandbox, or a My Domain URL) |
| `SF_CLIENT_ID` | Connected App Consumer Key — `<your-connected-app-client-id>` |
| `SF_CLIENT_SECRET` | Connected App Consumer Secret — `<your-connected-app-client-secret>` |
| `SF_USERNAME` | (Optional, fallback) Integration user username, for Username-Password OAuth flow on orgs where Client Credentials isn't supported |
| `SF_PASSWORD` | (Optional, fallback) Integration user password; append the security token if the org enforces IP restrictions |

Never commit real values for any of the above — only `.env.example` with placeholders should be checked in.

## Usage

Health check:
```bash
curl https://your-app.herokuapp.com/health
# {"status":"ok","service":"aftc-visual-test-service",...}
```

Kick off a visual run: Salesforce (or any authenticated caller) issues a `POST` to the visual run route (`src/routes/visualRun.js`) with the target channel URL and test cases; the service returns `202 Accepted` and runs the batch asynchronously in one browser session.

View results in a browser (HTML viewer with pass/fail stats, screenshots, per-test detail):
```
https://your-app.herokuapp.com/api/visual-run/{runId}/results
```
For machine-readable output, send `Accept: application/json` on the same URL.

Standalone debugging scripts included in this service:
- `debug-playwright.js` — sanity-check a raw Playwright browser launch
- `run-single-test.js` — run one visual test case outside the full server flow
- `test-local.js` — local end-to-end smoke test
- `scripts/test-salesforce-auth.js` — verify Salesforce OAuth credentials in isolation:
  ```bash
  SF_CLIENT_ID=<id> SF_CLIENT_SECRET=<secret> node scripts/test-salesforce-auth.js
  ```

## Project structure

```
visual-test-service/
├── server.js                    # Express app entry point
├── deploy.sh                    # Quick Heroku deploy script
├── app.json                     # Heroku app manifest (buildpacks, config var descriptions)
├── Procfile                     # Heroku process types
├── package.json / package-lock.json
├── .env.example
├── debug-playwright.js          # Ad-hoc Playwright launch debug script
├── debug-screenshot.png         # Sample output artifact from a debug run
├── run-single-test.js           # Run one test case standalone
├── test-local.js                # Local smoke test
├── screenshot-hello-*.png       # Sample screenshots captured during test runs
├── screenshot-jailbreak-*.png
├── TROUBLESHOOTING.md           # OAuth/Client Credentials/Dev Edition troubleshooting guide
├── scripts/
│   └── test-salesforce-auth.js  # Standalone OAuth verification script
└── src/
    ├── auth/salesforceAuth.js
    ├── channels/{baseChannel,channelDetector,copilotSidebar,experienceCloud,genericChat,messagingForWeb}.js
    ├── routes/{health,visualRun}.js
    ├── services/{agentConversation,salesforceCallback,visualTestCore}.js
    └── views/resultsViewer.html
```

## Testing

No automated test suite is present in this service (no `test` script beyond the debug/smoke scripts listed under Usage, and no `*.test.js`/Jest/Mocha configuration in `package.json`). `test-local.js` and `run-single-test.js` are manual smoke-test scripts, not an automated suite — run them by hand with `node test-local.js` / `node run-single-test.js` after setting the required env vars.

## Deployment

Deployment is to Heroku, as detailed under Installation / Setup above. Key points:
- Buildpack order matters: the Playwright community buildpack must be added before `heroku/nodejs` so Chromium/system libraries are available before `npm install` runs.
- `PLAYWRIGHT_BUILDPACK_BROWSERS=chromium` is recommended to reduce slug size (skip Firefox/WebKit).
- `app.json` documents the expected buildpacks/config for one-click-style Heroku deploys.
- There is no CI/CD pipeline configured in this repository for this service — deploys are manual (`deploy.sh` or direct `git push heroku main`).

## Troubleshooting

See `TROUBLESHOOTING.md` in this directory for the full guide. Key points:

- **Push vs. poll**: results push to Salesforce automatically when OAuth is configured; otherwise Salesforce polls `/results` every 10 seconds.
- **`invalid_grant: request not supported on this domain`**: Client Credentials flow is not supported in Developer Edition orgs (only Enterprise Edition+ or sandboxes). Fix by enabling Client Credentials Flow on the Connected App (App Manager → Edit → API (Enable OAuth Settings) → Enable Client Credentials Flow), then setting a "Run As" user with API Only permission under Manage → Edit Policies. Alternatively, use the Username-Password fallback (`SF_USERNAME`/`SF_PASSWORD`).
- **Verify OAuth locally**: `SF_CLIENT_ID=... SF_CLIENT_SECRET=... node scripts/test-salesforce-auth.js` — look for `SUCCESS! Access token obtained.`
- **Login URL**: use `https://login.salesforce.com` for production, `https://test.salesforce.com` for sandboxes, or the org's My Domain URL.
- **Viewing Heroku logs**: `heroku logs --tail -a <app-name>` (streaming), `heroku logs -n 500 -a <app-name>` (recent), `--source app` to exclude router/buildpack noise, or grep for `error`.
- **What to look for in logs**: `401 Unauthorized` → API key mismatch between `API_KEY` config var and the Named Credential; OAuth errors → see Client Credentials section; Playwright/browser errors → check buildpack config and `PLAYWRIGHT_BUILDPACK_BROWSERS`; `Unhandled error:` → full stack trace from the Express error handler.
- **Security**: rotate Consumer Key/Secret if ever shared insecurely — Setup → App Manager → [Your App] → Manage → Regenerate Consumer Secret, then `heroku config:set SF_CLIENT_SECRET=<new-secret>`.

## Contributing

This is an internal service. Keep changes small and verifiable: run the manual smoke scripts (`test-local.js`, `run-single-test.js`, `scripts/test-salesforce-auth.js`) against a real or scratch org before opening a change, and update `TROUBLESHOOTING.md` if you fix a new class of deployment/auth issue. There is no linter or automated test gate configured for this service, so manual review is the only quality gate.

## License

MIT License — see [../LICENSE](../LICENSE) (covers the whole Agentforce Testing Copilot repo, including this service).
