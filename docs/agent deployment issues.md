# Agent Deployment Issues

This document lists issues encountered during Agentforce agent deployment via Metadata API.

---

## 1. Invalid BotType: 'Agent' is not a valid value for the enum 'BotType'

- **Cause:** Bot metadata used `<type>Agent</type>`.
- **Detail:** The Metadata API BotType enum doesn't include "Agent" — it's for Einstein Bots. Agentforce agents use types like `InternalCopilot`.
- **Fix:** Remove `<type>Agent</type>` from the generated Bot XML.

---

## 2. Can't edit an active bot version

- **Cause:** Deploy tried to change the active BotVersion (e.g. `pronto_sales_assistant_marcos.v1`).
- **Detail:** Bot lifecycle: Draft → Committed → Published. Only one version can be active; committed/published versions cannot be edited.
- **Fix:** Deploy only NEW versions (e.g. v2). Never include existing active versions in the deploy payload.

---

## 3. Retrieved Bot XML includes existing botVersions

- **Cause:** Metadata API retrieve returns full Bot XML including `<botVersions>` with v1 (Active).
- **Detail:** Deploying that XML causes the API to process v1 and triggers "Can't edit an active bot version".
- **Fix:** For Phase 1, use `buildMinimalBotMetadataFromBotDefinition` instead of retrieved Bot XML — minimal Bot has no botVersions.

---

## 4. localMlDomain invalid at this location in type Bot

- **Error:** `Error parsing file: Element {http://soap.sforce.com/2006/04/metadata}localMlDomain invalid at this location in type Bot`
- **Cause:** Minimal Bot XML included `<localMlDomain><name>...</name></localMlDomain>`.
- **Detail:** For Agentforce bots, `localMlDomain` is invalid at that location in the Bot metadata type.
- **Fix:** Remove `localMlDomain` from minimal Bot XML; use only `<description>`.

---

## 5. Bot API Name validation

- **Error:** `The Bot API Name can only contain underscores and alphanumeric characters. It must be unique, begin with a letter, not include spaces, not end with an underscore, and not contain two consecutive underscores.`
- **Cause:** Bot API name didn't meet Metadata API rules.
- **Detail:** Seen in logs for `pronto_sales_assistant_marcos.bot-meta.xml`.

---

## 6. Not in package.xml

- **Error:** `Not in package.xml` for bot files.
- **Cause:** Bot metadata files were not listed in `package.xml` for the deploy.
- **Detail:** Seen in logs for `bots/pronto_sales_assistant/pronto_sales_assistant.bot-meta.xml`.

---

## 7. Repeated failure / deploy loop

- **Symptom:** Deploy kept failing with the same error repeatedly.
- **Cause:** Retry/poll logic kept re-running, but the underlying error (e.g. "Can't edit an active bot version" or "localMlDomain invalid") wasn't fixed.
- **Detail:** Resolved by fixing root causes above (minimal Bot without botVersions, without localMlDomain).

---

## 8. Metadata API retrieve may not return Bot for Agentforce agents

- **Detail:** For some Agentforce agents, Metadata API retrieve doesn't return a `.bot-meta.xml` file.
- **Fix:** Fallback to `buildMinimalBotMetadataFromBotDefinition` when retrieve returns empty.

---

## 9. BotType can't be updated

- **Error:** `BotType can't be updated.` on Bot deploy (e.g. `pronto_sales_assistant_marcos.bot`).
- **Cause:** Deploying a minimal Bot without `<type>` (or with a different type) when the Bot already exists. The Metadata API treats it as an update and rejects type changes.
- **Fix:** Include the org's Bot type in the deploy. Use `getBotMetadataForDeploy`: (1) retrieve Bot from org (has correct type), strip `botVersions`, deploy; (2) if retrieve fails, use minimal Bot with `<type>InternalCopilot</type>` (Agentforce default).

---

## 10. BotVersion not found in zipped directory

- **Error:** `An object 'pronto_sales_assistant_marcos.v2' of type BotVersion was named in package.xml, but was not found in zipped directory`
- **Cause:** The Metadata API does not find a separate BotVersion file regardless of path (flat, nested, botVersions subfolder, or -meta.xml). Multiple path attempts failed consistently.
- **Fix:** Embed the new BotVersion in the parent Bot XML as a child `<botVersions>` element. Deploy only the Bot (no BotVersion in package.xml, no separate .botVersion file). The zip contains: `package.xml` (Bot only) + `bots/{BotName}.bot` (Bot XML with `<botVersions><fullName>v2</fullName></botVersions>`). Do NOT include `<PlannerId>` — see issue #11.

---

## 11. PlannerId invalid at this location in type BotVersion

- **Error:** `Error parsing file: Element {http://soap.sforce.com/2006/04/metadata}PlannerId invalid at this location in type BotVersion`
- **Cause:** BotVersion XML fragment included `<PlannerId>...</PlannerId>` when embedding a new version in the parent Bot XML.
- **Detail:** `PlannerId` is not a valid element in the Metadata API `BotVersion` schema. The planner association for Agentforce agents is managed internally by Salesforce, not via BotVersion metadata.
- **Fix:** Remove `<PlannerId>` from the BotVersion fragment. A minimal new BotVersion only needs `<fullName>vN</fullName>`.

---

## 12. Required field is missing: entryDialog

- **Error:** `Required field is missing: entryDialog` on Bot deploy containing embedded `<botVersions>`.
- **Cause:** The `<botVersions>` fragment only contained `<fullName>vN</fullName>` — `entryDialog` is a required field on the `BotVersion` metadata type.
- **Detail:** Even when embedding a BotVersion inside the parent Bot XML, all required BotVersion fields must be present. `entryDialog` specifies the entry-point dialog for the version.
- **Fix:** Extract `entryDialog` from the existing BotVersion (via Metadata API retrieve of the Bot, before stripping `<botVersions>`). Include it in the new version fragment: `<botVersions><fullName>vN</fullName><entryDialog>...</entryDialog></botVersions>`. Fallback to `Main_Menu` if retrieve returns empty.

---

## 13. Invalid entry dialog on new BotVersion

- **Error:** `Invalid entry dialog: Welcome.` on Bot deploy with embedded `<botVersions>`.
- **Cause:** The `<entryDialog>Welcome</entryDialog>` was extracted from the existing v1 BotVersion, but the new v2 has no dialog definitions — `Welcome` doesn't exist in the new version.
- **Detail:** Creating BotVersions via Metadata API is fundamentally incompatible with Agentforce (InternalCopilot) agents. BotVersion requires `entryDialog` pointing to an existing `BotDialog`, but new versions have no dialogs. Dialog/planner structures are set up internally by Salesforce when versions are created through the Agentforce Builder or AFDX CLI.
- **Fix:** Abandoned Phase 1 (BotVersion creation via Metadata API) entirely. When no draft exists, deploy AiAuthoringBundle WITHOUT a `<target>` — this saves the agent script as a draft. New versions must be committed via the Agentforce Builder UI or AFDX CLI `publish` command. **Important:** Use the EXISTING bundle name from `getTargetBundleNameForDeploy` — do NOT invent a new name (e.g. `agent_v2`). A new bundle name creates a new agent instead of updating the existing one.

---

## 14. Deploy created new agent instead of updating existing

- **Symptom:** Deploy succeeded but created a completely new agent instead of updating the existing one.
- **Cause:** Used a new bundle name (e.g. `pronto_sales_assistant_marcos_v2`) when no draft existed. The Metadata API creates a new AiAuthoringBundle when the name doesn't exist, which registers as a new agent.
- **Fix:** When `target == null`, use the EXISTING `bundleName` from `getTargetBundleNameForDeploy` (e.g. `pronto_sales_assistant_marcos` or `pronto_sales_assistant_marcos_v1`). Deploying to that bundle updates the existing agent's draft content.

---

## 15. Tooling API PATCH returns 404 for BotVersion activation

- **Error:** HTTP 404 when attempting to PATCH BotVersion status via Tooling API.
- **Cause:** The Tooling API does not support PATCH on BotVersion objects. The standard endpoint `/services/data/vXX.0/tooling/sobjects/BotVersion/{id}` returns 404.
- **Fix:** Use the Connect REST API instead: `POST /services/data/v{version}/connect/bot-versions/{versionId}/activation` with body `{"status": "Active"}`. This is implemented in both `AgentVersionActivationService.cls` (Apex) and `metadata_api.py` (Python agent team).

---

## 16. UNKNOWN_EXCEPTION on AiAuthoringBundle deploy

- **Error:** `UNKNOWN_EXCEPTION` returned by Metadata API when deploying AiAuthoringBundle.
- **Cause:** The bundle name (e.g. `HelloWorld`) may collide with existing metadata. The exact trigger is opaque — Salesforce returns a generic error.
- **Detail:** Seen intermittently; the same deploy may succeed with a different bundle name suffix.
- **Fix:** Retry with the next bundle name variant (e.g. `HelloWorld` → `HelloWorld_v1`). `AgentScriptDeployPollQueueable` detects `UNKNOWN_EXCEPTION` in the error message and calls `AgentScriptDeployService.retryDeployWithBundleIndex` with an incremented index.

---

## 17. "Bundle version is published" error

- **Error:** `bundle version is published` when deploying AiAuthoringBundle with a target pointing to a committed/published version.
- **Cause:** The target `{Bot}.{BotVersion}` references a version that has already been committed or published (activated). Only Draft versions accept AiAuthoringBundle deploys.
- **Detail:** Agent version lifecycle: **Draft → Committed → Published**. `BotVersion.Status` alone cannot distinguish Draft from Committed (both show as non-Active). A version that was committed via Agentforce Builder or AFDX CLI is locked.
- **Fix:** Same retry logic as issue #16 — `AgentScriptDeployPollQueueable` treats this as retryable and tries the next bundle index. The general strategy in `getTargetForBundle` now returns `null` for ambiguous non-Active versions, triggering Phase 1 to create a guaranteed fresh Draft.

---

## 18. Deploying without target leaves draft only — activation finds old committed version

- **Error:** After deploy without `<target>` in bundle-meta.xml, activation picks up an old committed version instead of the newly deployed draft.
- **Cause:** When `<target>` is omitted, the AiAuthoringBundle deploy saves content as a draft but does NOT create or update a BotVersion. The activation query (`Status != 'Active' ORDER BY CreatedDate DESC`) then finds a stale committed version.
- **Detail:** This is the core difference between `ensureCommit=true` and `ensureCommit=false` in `AgentScriptMetadataDeployer`:
  - `ensureCommit=false` (Apply Fix UI): Deploys without target if no usable draft exists. Creates draft only — the user must commit/publish via Agentforce Builder.
  - `ensureCommit=true` (Autopilot loop): Runs Phase 1 (create BotVersion) + Phase 2 (deploy WITH target) so the version is committed and can be activated for the next test iteration.
- **Fix:** For automated flows (agent test team, autopilot), always use `ensureCommit=true` or the two-phase deploy pattern to ensure a committable version exists before activation.

---

## 19. autoUpdatePackage causes inclusion of all existing BotVersions

- **Error:** `Can't edit an active bot version` even when the deploy payload only contains a new version.
- **Cause:** `DeployOptions.autoUpdatePackage = true` causes the Metadata API to auto-include ALL existing BotVersions (including Active ones) in the deploy, regardless of what was in the zip.
- **Fix:** Always set `autoUpdatePackage = false` in deploy options. This is enforced in both `AgentScriptMetadataDeployer.cls` and `metadata_api.py`.

---

## 20. Callout-before-DML ordering in Apex deploy

- **Error:** `You have uncommitted work pending. Please commit or rollback before calling out` when deploying via Apex.
- **Cause:** Salesforce does not allow HTTP callouts after uncommitted DML operations in the same transaction. If recommendation status is updated (DML) before the Metadata API deploy callout, the transaction fails.
- **Fix:** In `AgentScriptDeployService.applyRecommendation`, the deploy callout (`deployUpdatedScript`) MUST happen before any DML (e.g. updating `Status__c`). The recommendation status update to `'Applying'` runs after the callout returns.

---

## 21. "Can't edit an active bot version" on Phase 1 retry

- **Error:** Phase 1 (BotVersion creation) fails with `Can't edit an active bot version` when the Bot XML includes existing active versions.
- **Cause:** Retrieved Bot XML includes `<botVersions>` with the active v1. Deploying that XML causes the API to process v1 alongside the new version.
- **Fix:** `AgentScriptMetadataDeployer.deployBotVersionOnly` now: (1) retrieves raw Bot XML, (2) extracts `entryDialog` from existing versions, (3) strips ALL `<botVersions>` elements, (4) injects only the new version fragment. The `AgentScriptDeployPollQueueable` also treats this error as retryable.

---

## Agent Test Team Deployment Flow

The autonomous testing agent team (`testing-agent-team/`) implements the same two-phase deploy pattern in Python, with these additional considerations:

1. **Deploy Bot** (`agents/deploy_bot.py`): Orchestrates the full deploy → activate cycle. Status transitions: `deploying` → `activating` → `done` (or `failed`). Supports `dry_run` mode (skips deploy entirely).

2. **Lead Orchestrator** (`agents/lead.py`): State machine phase order: context_fetch → generate → execute → judge → fix → gate → **deploy** → retest. On deploy failure, sets `iteration.phase = "deploy_failed"` and continues to next iteration. On success, calls `context_agent.refresh_after_deploy()` to refresh the script snapshot.

3. **Activation** (`salesforce/metadata_api.py:activate_latest_version`): Queries latest non-Active BotVersion, POSTs to Connect API. Returns `False` (no exception) if no draft found or agent is already active — the mission continues.

4. **Bundle Name Resolution**: `deploy_bot._bot_name_from_bundle` extracts bot name from bundle (e.g. `agent_v1` → `agent`). Must match the actual BotDefinition DeveloperName or the deploy targets the wrong agent.

---

## Summary Table

| # | Issue | Root Cause |
|---|-------|------------|
| 1 | Invalid BotType `Agent` | Wrong enum value in Bot XML |
| 2 | Can't edit active bot version | Deploy touched existing active version |
| 3 | Retrieved Bot includes botVersions | Metadata API returns full Bot with versions |
| 4 | localMlDomain invalid | Element not allowed for Agentforce Bot |
| 5 | Bot API name validation | Invalid characters/format in API name |
| 6 | Not in package.xml | Bot files missing from deploy package |
| 7 | Deploy loop | Same error repeated on retries |
| 8 | Retrieve returns empty | Agentforce agents sometimes not retrievable |
| 9 | BotType can't be updated | Minimal Bot missing type or type mismatch |
| 10 | BotVersion not found in zipped directory | Embed new version in Bot XML; no separate BotVersion file |
| 11 | PlannerId invalid in BotVersion | `PlannerId` is not a valid Metadata API element for BotVersion |
| 12 | Required field: entryDialog | BotVersion requires `entryDialog`; extract from existing version |
| 13 | Invalid entry dialog on new BotVersion | New BotVersion has no dialogs; deploy AiAuthoringBundle without target instead |
| 14 | Deploy created new agent instead of updating | Used new bundle name (e.g. agent_v2); must use existing bundle from getTargetBundleNameForDeploy |
| 15 | Tooling API PATCH 404 for BotVersion | Use Connect REST API POST for activation instead |
| 16 | UNKNOWN_EXCEPTION on bundle deploy | Retry with next bundle name variant (HelloWorld → HelloWorld_v1) |
| 17 | "Bundle version is published" | Target version is committed/locked; create fresh Draft via Phase 1 |
| 18 | Deploy without target → stale activation | No target = draft only; use ensureCommit=true for automated flows |
| 19 | autoUpdatePackage includes all versions | Always set autoUpdatePackage=false |
| 20 | Callout-before-DML ordering | Deploy callout must precede any DML in same Apex transaction |
| 21 | Active bot version error on Phase 1 | Strip existing botVersions from retrieved Bot XML before injecting new one |

---

## 22. Investigation: Einstein AI Agent API from Apex (2026-03-31)

### Goal
Replace the fragile two-phase Metadata API deploy with the Einstein AI Agent API (`/einstein/ai-agent/v1.1/authoring/`) used by the SF CLI.

### What the SF CLI Does (Verified from source)
```
1. GET  {orgUrl}/agentforce/bootstrap/nameduser     → Named User JWT
2. POST api.salesforce.com/einstein/ai-agent/v1.1/authoring/scripts     → compile
3. POST api.salesforce.com/einstein/ai-agent/v1.1/authoring/agents/{botId}/versions  → publish (creates BotVersion atomically)
4. Metadata API RETRIEVE: Bot, GenAiPlugin, GenAiFunction, Agent     → sync to local
5. Metadata API DEPLOY: AiAuthoringBundle with <target>Agent.vN</target>  → link bundle
6. POST {orgUrl}/connect/bot-versions/{botVersionId}/activation       → activate
```

### Tests Run

| Test | Endpoint | Auth | Result |
|------|----------|------|--------|
| api.salesforce.com + session token | `POST /einstein/ai-agent/v1.1/authoring/scripts` | Bearer (VF page session) | **404** — endpoint not found |
| test.api.salesforce.com + session token | `POST /einstein/ai-agent/v1.1/authoring/scripts` | Bearer (VF page session) | **503** — `Unable to tunnel through proxy` |
| JWT bootstrap (GET) | `GET {orgUrl}/agentforce/bootstrap/nameduser` | Cookie: sid={session} | **200 but HTML** — Salesforce redirect page, not JWT |
| JWT bootstrap (POST) | `POST {orgUrl}/agentforce/bootstrap/nameduser` | Bearer + Cookie | **200 but HTML** — same redirect page |

### Conclusion
**Einstein AI Agent API is NOT callable from Apex.** The JWT bootstrap endpoint requires browser context. The API endpoints return 404 (production) or 503 (test) with session tokens. This approach is a dead end for Apex-based deployment.

### Remote Site Settings Added
- `AFTC_Einstein_API` → `https://api.salesforce.com`
- `AFTC_Einstein_API_Test` → `https://test.api.salesforce.com`

---

## 23. Investigation: Phase 1 BotVersion Creation for ExternalCopilot Agents (2026-03-31)

### Problem
`deployBotVersionOnly()` fails for the `Healthcare_Agent` (ExternalCopilot type) because:
1. `retrieveBotMetadataRaw()` times out (30 SOAP polls with no delay)
2. Fallback `buildMinimalBotMetadataFromBotDefinition()` hardcodes `<type>InternalCopilot</type>`
3. Actual agent type is `ExternalCopilot`

### Bot Metadata Retrieved (via `sf project retrieve`)
```
force-app/main/default/bots/Healthcare_Agent/Healthcare_Agent.bot-meta.xml
```
- **Type:** `ExternalCopilot`
- **agentType:** `EinsteinServiceAgent`
- **contextVariables:** RoutableId, ContactId, EndUserId (each with 7 messageType mappings)
- **entryDialog (v5):** `Welcome`
- **botUser:** `merchant_support_agent.fbwvuuhhkfqn@orgfarm.salesforce.com`

### Tests Run

| Test | Bot XML | entryDialog | Result | Error |
|------|---------|-------------|--------|-------|
| Minimal + `InternalCopilot` | Minimal | Main_Menu | **Failed** | `BotType can't be updated.` |
| Minimal + no type | Minimal | Main_Menu | **Failed** | `BotType can't be updated.` |
| Minimal + `ExternalCopilot` | Minimal | Main_Menu | **Failed** | `Required fields are missing: [MasterLabel]` |
| Minimal + `ExternalCopilot` + label | Minimal | Main_Menu | **Failed** | `Invalid entry dialog: Main_Menu.` + `Conversation Definition Variable RoutableId can't be deleted` |
| Full Bot XML + separate .botVersion file | Full | Welcome | **Deployed but no v6 created** | MDAPI format ignores separate BotVersion files |
| Full Bot XML + inline `<botVersions>` | Full | Welcome | **Failed** | `Invalid entry dialog: Welcome.` |

### Root Cause
Creating a new BotVersion via Metadata API requires the full dialog/planner structure, not just an `entryDialog` reference. The `Welcome` dialog is defined inside v5's scope — a new empty v6 cannot reference it. **Phase 1 (BotVersion creation via Metadata API) is fundamentally broken for Agentforce ExternalCopilot agents.**

### Remaining Fix Options

**Option A: SF CLI from Heroku Agent**
The Python testing agent team on Heroku could call `sf agent publish authoring-bundle` via subprocess. This uses the Einstein API (with proper OAuth) to create versions atomically.

**Option B: Fix Bot XML Retrieve + Clone Full BotVersion**
Make `retrieveBotMetadataRaw` work (fix poll timing), then clone the entire active BotVersion (including all dialogs, planners, conversationVariables) with a new fullName. This is complex but stays within Apex.

**Option C: DX-Format Deploy via SF CLI**
Use `sf project deploy start` from the Heroku agent with the locally retrieved Bot metadata files (DX format handles separate .botVersion files correctly, unlike MDAPI SOAP deploy).

**Option D: Rethink the Autopilot Deploy Strategy**
Instead of creating BotVersions from Apex, have the autopilot deploy AiAuthoringBundle without target (draft only), then use a separate mechanism (UI, CLI, or scheduled job) to commit and activate.

---

## Test Scripts Created (2026-03-31)

| Script | Purpose | Status |
|--------|---------|--------|
| `scripts/test_einstein_api_step1_jwt.apex` | Test JWT bootstrap + api.salesforce.com reachability | Einstein API unreachable from Apex |
| `scripts/test_einstein_api_step2_compile.apex` | Test Einstein compile with session token and JWT | 404 on production, 503 on test |
| `scripts/test_einstein_api_step3_publish.apex` | Test Einstein publish endpoint | Blocked by compile failure |
| `scripts/test_einstein_api_step4_deploy_activate.apex` | Test existing deploy + activate flow | Confirmed "bundle version is published" bug |
| `scripts/test_fix_phase1_start.apex` | Start Phase 1 deploy (async) | entryDialog `Welcome` invalid for new version |
| `scripts/test_fix_phase2_and_activate.apex` | Phase 2 + activate after Phase 1 | Blocked by Phase 1 failure |
| `scripts/test_fix_diagnose_bottype.apex` | Diagnose Bot type mismatch | Confirmed type=ExternalCopilot, retrieve times out |
| `scripts/test_fix_bottype_bruteforce.apex` | Try all Bot types with checkOnly=true | ExternalCopilot correct, needs MasterLabel |
| `scripts/test_check_deploy.apex` | Check deploy status by ID | Used to diagnose async deploy results |
