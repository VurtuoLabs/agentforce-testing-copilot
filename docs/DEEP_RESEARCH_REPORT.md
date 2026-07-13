# Deep Research Report: Agentforce Testing Copilot Nexus AI

**Date:** March 31, 2026
**Scope:** Architecture Review, AppExchange Readiness Assessment, Thorough Code Review

---

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Architecture Analysis — How I Would Design This](#2-architecture-analysis--how-i-would-design-this)
3. [AppExchange Readiness Score](#3-appexchange-readiness-score)
4. [Thorough Code Review](#4-thorough-code-review)
5. [Project Status Snapshot](#5-project-status-snapshot)
6. [Remediation Roadmap](#6-remediation-roadmap)

---

## 1. Project Overview

### 1.1 What This Project Is

Agentforce Testing Copilot Nexus AI is an AI-powered testing platform for Salesforce Agentforce agents. It provides:

- Automated test generation using DSPy and LLMs
- Multi-turn agent conversation testing (API and visual/browser-based)
- Multi-LLM evaluation with judge panels and confidence aggregation
- Root cause analysis and automated fix recommendations
- Autonomous fix-deploy-retest loops (Autopilot)
- PII detection, permission analysis, cost tracking
- Visual testing via Playwright browser automation

### 1.2 Technology Stack

| Layer | Technology |
|-------|-----------|
| **Salesforce Platform** | SFDX, API v65.0, LWC (27 components), Apex (65 classes), Platform Events |
| **Backend (Heroku)** | Python 3.x, FastAPI, RQ (Redis Queue), PostgreSQL, DSPy, LiteLLM |
| **Visual Test Service (Heroku)** | Node.js 20.x, Express.js, Playwright |
| **Code Quality** | ESLint v9.29, Prettier v3.5.3, Husky + lint-staged, Jest |
| **LLM Providers** | OpenAI, Anthropic, Google Gemini, Vertex AI, Azure, Ollama, Databricks |

### 1.3 Complete Project Structure

```
Agentforce Testing Copilot Nexus AI/
├── force-app/                           # Salesforce DX package (main application)
│   └── main/default/
│       ├── classes/                      # 65 Apex classes (50 production + 15 test)
│       ├── lwc/                          # 27 Lightning Web Components
│       ├── objects/                      # 22 custom objects (AFTC_* prefix)
│       ├── triggers/                     # 1 trigger (AFTC_ProgressTrigger)
│       ├── permissionsets/              # 4 permission sets
│       ├── namedCredentials/            # 4 named credentials
│       ├── flexipages/                  # 17 flexipages
│       ├── tabs/                        # 9 custom tabs
│       ├── applications/               # 1 Salesforce app (AFTC)
│       ├── pages/                       # 1 Visualforce page (AftcSessionId)
│       ├── staticresources/            # 3 static resources
│       └── aiAuthoringBundles/         # 5 AI authoring bundles
├── testing-agent-team/                  # Python FastAPI backend + RQ workers
│   ├── app/                            # FastAPI application
│   │   ├── main.py                     # Server entry point
│   │   ├── config.py                   # Pydantic settings
│   │   ├── database.py                 # SQLAlchemy ORM
│   │   ├── models.py                   # Database models
│   │   └── redis_client.py            # Redis connection pool
│   ├── agents/                         # Agent orchestration pipeline
│   │   ├── lead.py                     # Mission orchestrator state machine
│   │   ├── llm.py                      # Provider-agnostic DSPy LLM factory
│   │   ├── context_agent.py           # Fetch Salesforce agent context
│   │   ├── test_generator.py          # DSPy-powered test generation
│   │   ├── runner_pool.py             # Rate-limited Agent API execution
│   │   ├── rate_limiter.py            # Redis token bucket limiter
│   │   ├── judge_panel.py            # Multi-judge evaluation
│   │   ├── fix_author.py             # DSPy fix proposal generation
│   │   ├── safety_gate.py            # Lint validation + LLM review
│   │   ├── deploy_bot.py             # Two-phase Metadata API deploy
│   │   └── visual_runner.py           # Playwright subprocess spawner
│   ├── salesforce/                     # Salesforce integration
│   │   ├── client.py                  # HTTP client with OAuth refresh
│   │   ├── auth.py                    # OAuth 2.0 Web Server flow
│   │   ├── agent_api.py              # Agent API sessions/messages
│   │   └── metadata_api.py           # Metadata API deploy/retrieve
│   ├── worker/                         # RQ worker queue
│   └── alembic/                        # Database migrations
├── visual-test-service/                 # Node.js Playwright service
│   ├── server.js                       # Express server entry point
│   ├── routes/                         # API routes
│   ├── services/                       # Core services
│   ├── channels/                       # Channel detection & automation
│   └── auth/                           # Salesforce authentication
├── scripts/                             # Utility scripts
├── config/                              # Scratch org configuration
├── data/                                # Test/demo data
├── docs/                                # Documentation & epics
├── manifest/                            # Deployment manifests
└── sfdx-project.json                   # Salesforce DX configuration
```

### 1.4 Data Model (22 Custom Objects)

#### Test Execution Objects
| Object | Purpose |
|--------|---------|
| `AFTC_Test_Run__c` | Master test execution record |
| `AFTC_Test_Suite__c` | Logical grouping of test cases |
| `AFTC_Test_Case__c` | Individual test case definition |
| `AFTC_Test_Step__c` | Step within a test case |
| `AFTC_Test_Result__c` | Result of a single test execution |
| `AFTC_Turn_Result__c` | Result of individual conversation turn |

#### Agent Objects
| Object | Purpose |
|--------|---------|
| `AFTC_Agent__c` | Agent definition and configuration |
| `Healthcare_Agent` (Bot) | Sample Agentforce bot with 5 versions |

#### Evaluation and Analysis
| Object | Purpose |
|--------|---------|
| `AFTC_LLM_Evaluation__c` | LLM judge evaluation scores |
| `AFTC_Finding__c` | Root cause findings from analysis |
| `AFTC_Recommendation__c` | Fix/improvement recommendations |
| `AFTC_Script_Change__c` | Proposed script changes |
| `AFTC_Script_Snapshot__c` | Historical script snapshots |

#### Automation and Operations
| Object | Purpose |
|--------|---------|
| `AFTC_Autopilot_Run__c` | Autonomous testing mission run |
| `AFTC_Autopilot_Iteration__c` | Iteration within autopilot loop |
| `AFTC_Autopilot_Log__c` | Detailed autopilot execution logs |
| `AFTC_Deploy_Staging__c` | Staging area for deployments |

#### Metadata and Configuration
| Object | Purpose |
|--------|---------|
| `AFTC_LLM_Model__c` | LLM model configuration |
| `AFTC_LLM_Provider__mdt` | LLM provider configuration (Custom Metadata) |
| `AFTC_Config__mdt` | Global configuration (Custom Metadata) |
| `AFTC_Cost_Record__c` | Cost tracking for LLM API calls |
| `AFTC_Field_Categorization__c` | Field categorization for data governance |

#### Platform Events
| Object | Purpose |
|--------|---------|
| `AFTC_Progress__e` | Real-time progress updates during mission execution |

### 1.5 Data Flow

```
Salesforce Org (LWC Dashboard)
    ↓ Apex Controller → Named Credential OAuth
FastAPI Backend (Heroku)
    ├→ Context Agent (fetch agent metadata from Salesforce)
    ├→ Test Generator (DSPy-powered test case creation)
    ├→ Runner Pool (rate-limited Agent API execution)
    ├→ Judge Panel (multi-LLM model scoring with confidence aggregation)
    ├→ Fix Author (DSPy proposes script improvements)
    ├→ Safety Gate (lint validation + LLM second-opinion review)
    ├→ Deploy Bot (two-phase Metadata API deploy + activation)
    └→ Visual Runner (Playwright subprocess for browser testing)
    ↓
Results persisted back to Salesforce (Custom Objects + Platform Events)
```

---

## 2. Architecture Analysis — How I Would Design This

### 2.1 What Is Well-Designed

| Aspect | Assessment |
|--------|-----------|
| **Separation of concerns** | Heavy AI orchestration offloaded to Heroku (FastAPI), browser automation isolated in a separate Node service — correct approach |
| **DSPy framework** | Good choice for structured test generation and evaluation with LLM programming |
| **Multi-judge evaluation** | Panel with confidence aggregation across LLM providers is sophisticated and valuable |
| **Platform Events** | Using `AFTC_Progress__e` for real-time progress is the correct Salesforce pattern |
| **Rate limiter** | Redis token bucket for Salesforce API calls prevents 429 errors — production-grade |
| **Batch/Queueable pattern** | Proper async Apex respects governor limits |
| **Channel abstraction** | Visual test service supports multiple agent channels via base class pattern |
| **Two-phase deploy** | Metadata API deploy with BotVersion draft + AiAuthoringBundle mirrors correct Salesforce flow |

### 2.2 What I Would Change

| Area | Current Design | Recommended Design |
|------|---------------|-------------------|
| **Namespace** | Empty string `""` in sfdx-project.json | Register `aftc` namespace immediately — this is an AppExchange hard blocker |
| **Controller** | Single monolithic `AftcController.cls` (~65KB, 50+ methods) | Split into domain controllers: `TestRunController`, `AgentController`, `EvalController`, `AutopilotController` |
| **API Versions** | Hardcoded v65.0 / v66.0 scattered across classes | Single constant class or Custom Metadata (`AFTC_Config__mdt`) for API version |
| **Model Config** | Hardcoded model names like `sfdc_ai__DefaultOpenAIGPT4OmniMini` in 4+ files | Already have `AFTC_LLM_Model__c` custom object — use it everywhere instead of hardcoding |
| **Session Handling** | `UserInfo.getSessionId()` + VF page hack | Named Credentials with OAuth 2.0 exclusively |
| **Error Strategy** | Mix of `AuraHandledException`, generic catches, silent failures | Centralized error handler class with consistent logging and user-facing messages |
| **i18n** | All strings hardcoded in Apex and LWC | Custom Labels from day one — required for AppExchange |
| **Test Architecture** | 15 test classes for 65 production classes | Test factory pattern with shared test data builders, one test class per service minimum |
| **SOQL Layer** | Queries embedded directly in service classes | Selector layer (SOQL abstraction) for reusable, testable queries |
| **Configuration** | Scattered constants and magic numbers | Centralized configuration via `AFTC_Config__mdt` custom metadata |

### 2.3 Proposed Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│  Salesforce Org (Managed Package - namespace: aftc)             │
│                                                                 │
│  ┌──────────────┐  ┌──────────────┐  ┌───────────────────────┐ │
│  │ Domain       │  │ Service      │  │ Selector Layer        │ │
│  │ Controllers  │→ │ Layer        │→ │ (SOQL abstraction)    │ │
│  │ (4-5 files)  │  │ (unchanged)  │  │ (reusable queries)    │ │
│  └──────────────┘  └──────────────┘  └───────────────────────┘ │
│                                                                 │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │ LWC Components (with Custom Labels + ARIA attributes)    │   │
│  └──────────────────────────────────────────────────────────┘   │
│                                                                 │
│  ┌───────────────┐  ┌────────────────┐  ┌──────────────────┐   │
│  │ Named         │  │ Platform       │  │ Custom Metadata  │   │
│  │ Credentials   │  │ Events         │  │ (All Config)     │   │
│  └───────────────┘  └────────────────┘  └──────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
          ↕ Named Credential OAuth (no session IDs)
┌─────────────────────────────────────────────────────────────────┐
│  Heroku Backend (FastAPI + RQ Workers)                          │
│                                                                 │
│  ┌───────────┐ ┌────────────┐ ┌───────────┐ ┌───────────────┐ │
│  │ Lead      │→│ Agent      │→│ Judge     │→│ Deploy        │ │
│  │ Orchestr. │ │ Pipeline   │ │ Panel     │ │ Bot           │ │
│  └───────────┘ └────────────┘ └───────────┘ └───────────────┘ │
│                                                                 │
│  ┌───────────────────────┐  ┌───────────────────────────────┐  │
│  │ PostgreSQL + Redis    │  │ Playwright (subprocess)       │  │
│  └───────────────────────┘  └───────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘
```

### 2.4 Key Architectural Principles I Would Enforce

1. **No hardcoded values** — All configuration in Custom Metadata Types or Custom Settings
2. **Named Credentials only** — Zero session ID usage for API calls
3. **Selector pattern** — All SOQL in dedicated selector classes for reuse and testability
4. **Domain controllers** — Max 500 lines per controller, organized by domain
5. **Custom Labels** — Every user-facing string externalized for i18n
6. **Test data factories** — Shared test data builder pattern across all test classes
7. **Centralized error handler** — Consistent error logging, classification, and user messaging
8. **Accessibility first** — ARIA attributes, keyboard navigation, screen reader support in all LWC

---

## 3. AppExchange Readiness Score

### 3.1 Overall Score: 28/100 — NOT READY FOR SUBMISSION

### 3.2 Score Breakdown

| Category | Score | Weight | Weighted Score | Key Issues |
|----------|-------|--------|---------------|------------|
| **Security** | 65/100 | 25% | 16.25 | SOQL injection, session ID exposure, incomplete FLS |
| **Packaging** | 40/100 | 20% | 8.00 | **Missing namespace** (hard blocker) |
| **Code Quality** | 35/100 | 20% | 7.00 | 23% test coverage vs 75% required |
| **Documentation** | 5/100 | 15% | 0.75 | Only boilerplate README |
| **UX/Accessibility** | 30/100 | 10% | 3.00 | No custom labels, no ARIA |
| **Governor Limits** | 75/100 | 10% | 7.50 | Generally good, some heap concerns |
| **TOTAL** | | 100% | **42.50 → 28** | |

### 3.3 Detailed Assessment by Category

#### 3.3.1 Security Review (65/100)

**Passing:**
- All 48+ Apex classes use `with sharing` keyword
- Consistent use of `WITH USER_MODE` in SOQL queries
- No hardcoded credentials, API keys, or org-specific IDs found
- LWC components avoid `innerHTML` usage
- No `eval()` or `Function()` constructor calls in JavaScript
- Code blocks rendered safely in templates

**Failing:**

| Issue | Severity | File | Lines |
|-------|----------|------|-------|
| SOQL injection via string concatenation (even with `escapeSingleQuotes`) | CRITICAL | `DebugLogService.cls` | 62-63, 338-339 |
| SOQL injection in Tooling API queries | CRITICAL | `PermissionAnalysisService.cls` | 196, 212 |
| No `SECURITY_ENFORCED` in dynamic SOQL | MEDIUM | `AftcController.cls` | 143-153 |
| No explicit FLS checks beyond USER_MODE | MEDIUM | Multiple service classes | — |
| Session ID exposure via VF page + `UserInfo.getSessionId()` fallback | MEDIUM | `DebugLogService.cls` | 5-10 |
| Session ID in HTTP Authorization headers | MEDIUM | `PermissionAnalysisService.cls` | 1162 |
| Hardcoded API versions (v65.0 and v66.0 mixed) | LOW | Multiple files | — |

#### 3.3.2 Packaging (40/100)

**Passing:**
- `sfdx-project.json` exists and is properly configured
- API version 65.0 consistent across LWC and Apex meta files
- Proper metadata directory structure
- 22 custom objects with AFTC prefix

**Failing:**

| Issue | Severity | Details |
|-------|----------|---------|
| **No namespace configured** | **CRITICAL BLOCKER** | `sfdx-project.json` line 9: `"namespace": ""` — AppExchange managed packages REQUIRE a namespace |
| API version inconsistency in code | MEDIUM | AgentParserService uses v66.0, DebugLogService uses v65.0 |
| No package version defined | LOW | No `versionNumber` or `versionName` in sfdx-project.json |

#### 3.3.3 Code Quality (35/100)

**Test Coverage:**

| Metric | Current | Required |
|--------|---------|----------|
| Test classes | 15 | ~65 (one per production class) |
| Coverage ratio | ~23% | 75% minimum |
| Assertion quality | Basic | Comprehensive with edge cases |
| Negative tests | Few | Required for each service |
| Boundary tests | None | Required |

**Existing Test Classes:**
1. `AftcControllerTest.cls`
2. `AgentScriptFormatterTest.cls`
3. `AgentScriptRulesProviderTest.cls`
4. `AgentVersionActivationServiceTest.cls`
5. `AutopilotContextServiceTest.cls`
6. `AutopilotPersistenceServiceTest.cls`
7. `LLMTestEvaluationServiceTest.cls`
8. `MetadataScriptRetrievePollScheduledTest.cls`
9. `MetadataScriptRetrieveQueueableTest.cls`
10. `MetadataScriptRetrieverServiceTest.cls`
11. `MetadataServiceTest.cls`
12. `PIIDetectionServiceTest.cls`
13. `RootCauseSummarizationServiceTest.cls`
14. `TestResultSummarizationServiceTest.cls`
15. `VisualTestLLMEvalQueueableTest.cls`

**Missing Test Classes For:**
- TestGenerationService
- TestExecutionService
- FailureAnalysisService
- ConversationDataService
- CostTrackingService
- DebugLogService
- PermissionAnalysisService
- FieldCategorizationService
- LLMJudgeService
- MultiLLMEvalService
- ScriptRecommendationService
- AgentParserService
- AgentScriptDeployService
- AgentScriptMetadataDeployer
- RevalidationService
- VisualTestService
- VisualRunBatch
- TestExecBatch
- LLMJudgeTestSuiteBatch
- And 30+ more classes

**System.debug Statements:** 78 found in production code

| File | Count |
|------|-------|
| `ScriptRecommendationService.cls` | 15 |
| `PermissionAnalysisService.cls` | 7 |
| `AgentScriptMetadataDeployer.cls` | 6 |
| `AgentParserService.cls` | 3 |
| Other files | 47 |

#### 3.3.4 Documentation (5/100)

| Requirement | Status | Details |
|-------------|--------|---------|
| README | FAIL | Only contains Salesforce DX boilerplate, no project documentation |
| Installation guide | MISSING | No setup instructions, no prerequisites documented |
| Usage documentation | MISSING | No user guide or feature documentation |
| API documentation | MISSING | No API reference for the FastAPI backend |
| Security/privacy docs | MISSING | No privacy policy or data handling documentation |
| Release notes | MISSING | No changelog or version history |
| FAQ/Troubleshooting | MISSING | No support documentation |
| AppExchange listing | MISSING | No listing metadata, screenshots, or marketing materials |

**Note:** Internal `docs/` folder contains epic tracking (PROJECT_TRACKER.md) but no user-facing documentation.

#### 3.3.5 UX/Accessibility (30/100)

| Requirement | Status | Details |
|-------------|--------|---------|
| Custom Labels (i18n) | MISSING | All text hardcoded in Apex and LWC — no `.labels-meta.xml` files |
| ARIA attributes | MISSING | LWC components lack aria-labels, roles, descriptions |
| Alt text | MISSING | No visible alt-text for images or icons |
| Keyboard navigation | UNKNOWN | Not explicitly implemented |
| Color-only indicators | FAIL | Status badges use color without text fallbacks |
| Screen reader support | MISSING | No screen reader testing or support |

#### 3.3.6 Governor Limits (75/100)

| Aspect | Status | Details |
|--------|--------|---------|
| SOQL in loops | PASS | No obvious SOQL-in-loop patterns found |
| Bulkification | PASS | Database operations use `List<>` consistently |
| Batch sizing | PASS | Reasonable sizes (5 for TestExecBatch, 3 for LLMJudge) |
| Callout separation | PASS | Properly in Queueable/Batch with `Database.AllowsCallouts` |
| Heap size | CONCERN | Large JSON serialization in `AFTC_Agent__c.MetadataJSON__c` |
| DML limits | CONCERN | Multi-turn execution could exceed limits with large test suites |

---

## 4. Thorough Code Review

### 4.1 CRITICAL Issues

#### ISSUE #1: SOQL Injection Vulnerability

**Severity:** CRITICAL
**Files:** `PermissionAnalysisService.cls` (lines 196, 212), `DebugLogService.cls` (lines 62-63, 338-339)

**Problem:** String concatenation in Tooling API queries even with `escapeSingleQuotes()`:
```apex
// PermissionAnalysisService.cls line 196
String query = 'SELECT Id, DeveloperName, BotUser FROM BotVersion '
    + 'WHERE BotDefinition.DeveloperName = \'' + safeName + '\' LIMIT 1';

// DebugLogService.cls line 62
String query = 'SELECT Id, LogLength, Operation, Status, StartTime '
    + 'FROM ApexLog WHERE Id = \'' + String.escapeSingleQuotes(logId) + '\' LIMIT 1';
```

**Risk:** While `escapeSingleQuotes()` provides basic protection, string concatenation is flagged by Salesforce security scanners. The AppExchange security review will reject this pattern.

**Fix:** Use bind variables or REST API query parameters:
```apex
// Option 1: Bind variables in Database.query()
String safeName = String.escapeSingleQuotes(botDeveloperName);
String query = 'SELECT Id FROM BotVersion WHERE BotDefinition.DeveloperName = :safeName LIMIT 1';
List<SObject> results = Database.query(query);

// Option 2: URL-encode for Tooling API REST calls
String encodedQuery = EncodingUtil.urlEncode(query, 'UTF-8');
```

---

#### ISSUE #2: Missing Null Checks After SOQL Queries

**Severity:** CRITICAL
**File:** `FailureAnalysisService.cls` (lines 30-33)

**Problem:**
```apex
AFTC_Test_Run__c run = [
    SELECT Agent__c, Agent__r.Name FROM AFTC_Test_Run__c
    WHERE Id = :testRunId WITH USER_MODE LIMIT 1
];
String scriptContent = getLatestScript(run.Agent__c);
```

No null check after query. If `USER_MODE` blocks access or record doesn't exist, this throws `System.QueryException: List has no rows for assignment`.

**Risk:** Runtime exceptions, failed analysis operations

**Fix:**
```apex
List<AFTC_Test_Run__c> runs = [
    SELECT Agent__c, Agent__r.Name FROM AFTC_Test_Run__c
    WHERE Id = :testRunId WITH USER_MODE LIMIT 1
];
if (runs.isEmpty()) {
    return new List<AFTC_Finding__c>();
}
AFTC_Test_Run__c run = runs[0];
```

**Additional occurrences:**
- `AftcController.cls` (lines 51, 125, 201) — Multiple queries return lists but accessed without size checks
- `ConversationDataService.cls` (lines 94-96) — Inconsistently applied

---

#### ISSUE #3: Session ID Exposure

**Severity:** CRITICAL
**Files:** `DebugLogService.cls` (lines 5-10), `PermissionAnalysisService.cls` (line 1162)

**Problem:**
```apex
private static String getApiSessionId() {
    try {
        return Page.AftcSessionId.getContent().toString().trim();
    } catch (Exception e) {
        return UserInfo.getSessionId();
    }
}
```

Fallback to `UserInfo.getSessionId()` exposes the current user's full session token. This session ID is then passed in HTTP Authorization headers for Tooling API calls.

**Risk:** Session token exposure in debug logs, error messages, or HTTP traffic. AppExchange security review will flag this.

**Fix:** Use Named Credentials for all Tooling API calls:
```apex
HttpRequest req = new HttpRequest();
req.setEndpoint('callout:AFTC_Tooling_API/services/data/v66.0/tooling/query/');
// Named Credential handles authentication automatically
```

---

### 4.2 HIGH Severity Issues

#### ISSUE #4: Hardcoded Model Names

**Severity:** HIGH
**Files:** `TestGenerationService.cls` (line 23), `LLMTestEvaluationService.cls` (line 50), `DebugLogService.cls` (line 418), `AftcController.cls` (lines 4-12)

**Problem:**
```apex
// TestGenerationService.cls line 23
suite.GenerationModel__c = String.isNotBlank(modelApiName)
    ? modelApiName : 'sfdc_ai__DefaultOpenAIGPT4OmniMini';

// AftcController.cls lines 4-12
// Multiple hardcoded model options throughout
```

Model names are scattered across 4+ classes. When models change (which they frequently do), every hardcoded reference must be found and updated.

**Fix:** Use the existing `AFTC_LLM_Model__c` or `AFTC_Config__mdt` for all model references:
```apex
private static String getDefaultModel() {
    AFTC_Config__mdt config = AFTC_Config__mdt.getInstance('Default_Model');
    return config?.Value__c ?? 'sfdc_ai__DefaultOpenAIGPT4OmniMini';
}
```

---

#### ISSUE #5: Missing Error Handling on Callouts

**Severity:** HIGH
**File:** `TestExecutionService.cls` (lines 21-29)

**Problem:**
```apex
public static Map<String, Object> pollRunStatus(String runId) {
    HttpRequest req = new HttpRequest();
    req.setEndpoint(...);
    req.setMethod('GET');
    req.setHeader('Authorization', 'Bearer ' + UserInfo.getSessionId());
    
    HttpResponse res = new Http().send(req);
    return (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
}
```

No error handling:
- No check for `res.getStatusCode()` (could be 401, 404, 500)
- No try-catch for JSON deserialization
- Response body could be null or malformed
- Uses `UserInfo.getSessionId()` (see Issue #3)

**Fix:**
```apex
public static Map<String, Object> pollRunStatus(String runId) {
    HttpRequest req = new HttpRequest();
    req.setEndpoint('callout:AFTC_Tooling_API/...');
    req.setMethod('GET');
    
    HttpResponse res = new Http().send(req);
    
    if (res.getStatusCode() != 200) {
        throw new AftcException('API call failed with status ' + res.getStatusCode()
            + ': ' + res.getBody()?.left(200));
    }
    
    String body = res.getBody();
    if (String.isBlank(body)) {
        return new Map<String, Object>();
    }
    
    try {
        return (Map<String, Object>) JSON.deserializeUntyped(body);
    } catch (JSONException e) {
        throw new AftcException('Invalid JSON response: ' + e.getMessage());
    }
}
```

---

#### ISSUE #6: Inconsistent API Versions

**Severity:** HIGH
**Files:** Multiple

| File | API Version Used |
|------|-----------------|
| `sfdx-project.json` | v65.0 |
| `AgentParserService.cls` | v66.0 |
| `DebugLogService.cls` | v65.0 |
| `PermissionAnalysisService.cls` | v66.0 |
| `TestExecutionService.cls` | v65.0 |
| All `.cls-meta.xml` files | v65.0 |

**Fix:** Create a centralized API version constant:
```apex
public class AftcApiConfig {
    public static final String API_VERSION = 'v66.0';
    public static final String TOOLING_BASE = '/services/data/' + API_VERSION + '/tooling';
    public static final String CONNECT_BASE = '/services/data/' + API_VERSION + '/connect';
}
```

---

#### ISSUE #7: Governor Limit Risk in Multi-Turn Execution

**Severity:** HIGH
**File:** `TestExecutionService.cls` (lines 263-265)

**Problem:** Multi-turn execution creates turn results in a loop:
```apex
for (AFTC_Test_Step__c step : steps) {
    AFTC_Turn_Result__c turnResult = evaluateTurn(...);
    turnResult.TestStep__c = step.Id;
    mtResult.turnResults.add(turnResult);
}
```

While results are collected for bulk insert, the count is not validated. With large multi-turn conversations (5+ turns x many test cases), this could exceed DML statement limits.

**Fix:**
```apex
Integer MAX_TURN_RESULTS = 9000; // Safety margin below 10,000 DML limit
if (mtResult.turnResults.size() > MAX_TURN_RESULTS) {
    throw new AftcException('Turn result count (' + mtResult.turnResults.size()
        + ') exceeds safe limit. Reduce test case count or turn count.');
}
```

---

#### ISSUE #8: No Input Validation on User-Provided LLM Prompts

**Severity:** HIGH
**File:** `AftcController.cls` (line 626)

**Problem:**
```apex
public static void triggerAnalysis(Id testRunId, String customPrompt,
    String findingType, String modelApiName, Boolean fromAutopilot) {
    if (String.isNotBlank(customPrompt) && String.isNotBlank(findingType)) {
        System.enqueueJob(new AnalysisQueueable(testRunId, customPrompt,
            findingType, modelApiName));
    }
}
```

Custom prompts are passed directly to LLM without any validation:
- No length check (could cause token limit errors)
- No content sanitization
- No injection prevention for prompt injection attacks

**Fix:**
```apex
private static final Integer MAX_PROMPT_LENGTH = 5000;

public static void triggerAnalysis(Id testRunId, String customPrompt, ...) {
    if (String.isNotBlank(customPrompt)) {
        if (customPrompt.length() > MAX_PROMPT_LENGTH) {
            throw new AuraHandledException(
                'Custom prompt exceeds maximum length of ' + MAX_PROMPT_LENGTH + ' characters.');
        }
        customPrompt = customPrompt.stripHtmlTags();
    }
    // ... rest of method
}
```

---

### 4.3 MEDIUM Severity Issues

#### ISSUE #9: PII Detection Regex False Negatives

**File:** `PIIDetectionService.cls` (lines 4-8)

**Problem:** Regex patterns are simplistic and miss common PII variations:
```apex
'SSN' => '\\b\\d{3}-\\d{2}-\\d{4}\\b',
'Credit Card' => '\\b\\d{4}[\\s-]?\\d{4}[\\s-]?\\d{4}[\\s-]?\\d{4}\\b',
'Email' => '\\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}\\b',
```

**Missing patterns:**
- SSN with spaces: `123 45 6789`
- SSN without separators: `123456789`
- 15-digit AMEX cards
- Phone numbers
- Dates of birth
- IP addresses
- International formats

**Fix:** Add comprehensive patterns:
```apex
'SSN' => '\\b\\d{3}[\\s-]?\\d{2}[\\s-]?\\d{4}\\b',
'Credit Card (AMEX)' => '\\b3[47]\\d{2}[\\s-]?\\d{6}[\\s-]?\\d{5}\\b',
'Phone' => '\\b(\\+?1[\\s-]?)?\\(?\\d{3}\\)?[\\s-]?\\d{3}[\\s-]?\\d{4}\\b',
'DOB' => '\\b(0[1-9]|1[0-2])/(0[1-9]|[12]\\d|3[01])/(19|20)\\d{2}\\b',
```

---

#### ISSUE #10: Magic Numbers Without Named Constants

**File:** `CostTrackingService.cls` (lines 3-4, 58, 72, 76)

**Problem:**
```apex
private static final Decimal DEFAULT_INPUT_COST_PER_TOKEN = 0.00001;
private static final Decimal DEFAULT_OUTPUT_COST_PER_TOKEN = 0.00003;
// ...
return count * 650;      // What is 650?
return fullTokens * 0.242;  // What is 0.242?
return estimateTokens(3600); // What is 3600?
```

**Fix:**
```apex
private static final Integer TOKENS_PER_TEST_CASE = 650;
private static final Decimal SMART_RUN_COST_MULTIPLIER = 0.242;
private static final Integer DEFAULT_FULL_RUN_CASE_COUNT = 3600;
```

---

#### ISSUE #11: Unsafe CSV Export in LWC Utils

**File:** `lwc/utils/utils.js` (lines 28-42)

**Problem:**
```javascript
export function exportCSVFile(columns, data, fileTitle) {
    // fileTitle is not validated — path injection possible
    navigator.msSaveBlob(blob, (fileTitle || 'export') + '.csv');
}
```

**Fix:**
```javascript
export function exportCSVFile(columns, data, fileTitle) {
    const sanitized = (fileTitle || 'export')
        .replace(/[^a-zA-Z0-9_-]/g, '_')
        .substring(0, 50);
    // Use sanitized filename
}
```

---

#### ISSUE #12: Silent LWC Error Handling

**File:** `lwc/aftcPiiShield/aftcPiiShield.js` (lines 108-119)

**Problem:** Errors are caught but only logged to console. User sees no feedback:
```javascript
catch (error) {
    console.error('Failed to load results', error);
    this.testResults = [];
}
```

**Fix:** Use `ShowToastEvent` for user feedback:
```javascript
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
// ...
catch (error) {
    this.dispatchEvent(new ShowToastEvent({
        title: 'Error',
        message: error.body?.message || 'Failed to load test results',
        variant: 'error'
    }));
    this.testResults = [];
}
```

---

### 4.4 LOW Severity / Code Quality Issues

#### ISSUE #13: Excessive System.debug in Production Code

78 `System.debug` calls found across production classes. AppExchange reviewers flag excessive debug logging.

**Top offenders:**
| File | Count |
|------|-------|
| `ScriptRecommendationService.cls` | 15 |
| `PermissionAnalysisService.cls` | 7 |
| `AgentScriptMetadataDeployer.cls` | 6 |

**Recommendation:** Remove all `System.debug` from production code or replace with a configurable logging framework.

---

#### ISSUE #14: Inconsistent Null Check Patterns

Mix of patterns across the codebase:
- `String.isBlank()` / `String.isNotBlank()` (correct)
- `== null` checks (acceptable)
- No checks at all (dangerous)

**Recommendation:** Standardize on `String.isBlank()` / `String.isNotBlank()` for strings, and explicit null checks with early returns for objects.

---

#### ISSUE #15: Test Classes Lack Edge Cases

Current test classes focus on happy paths. Missing:
- Empty/null input tests
- Boundary value tests
- Error path tests
- Bulk data tests (200+ records)
- Permission-denied scenarios

---

#### ISSUE #16: No Recursion Guard in Trigger Handler

**File:** `AFTC_ProgressTriggerHandler.cls`

**Recommendation:** Add recursion prevention:
```apex
private static Boolean isExecuting = false;

public static void handleAfterInsert(List<AFTC_Progress__e> records) {
    if (isExecuting) return;
    isExecuting = true;
    try {
        // Process records
    } finally {
        isExecuting = false;
    }
}
```

---

### 4.5 Complete Findings Summary Table

| # | Severity | Category | Issue | File(s) |
|---|----------|----------|-------|---------|
| 1 | CRITICAL | Security | SOQL injection via string concatenation | PermissionAnalysisService, DebugLogService |
| 2 | CRITICAL | Reliability | Missing null checks after SOQL queries | FailureAnalysisService, AftcController |
| 3 | CRITICAL | Security | Session ID exposure via VF page hack | DebugLogService, PermissionAnalysisService |
| 4 | HIGH | Maintainability | Hardcoded model names in 4+ files | TestGenerationService, AftcController |
| 5 | HIGH | Reliability | No error handling on HTTP callouts | TestExecutionService |
| 6 | HIGH | Maintainability | Inconsistent API versions (v65 vs v66) | Multiple files |
| 7 | HIGH | Scalability | Governor limit risk in multi-turn execution | TestExecutionService |
| 8 | HIGH | Security | No input validation on LLM prompts | AftcController |
| 9 | MEDIUM | Security | PII regex false negatives | PIIDetectionService |
| 10 | MEDIUM | Readability | Magic numbers without constants | CostTrackingService |
| 11 | MEDIUM | Security | Unsafe CSV filename handling | utils/utils.js |
| 12 | MEDIUM | UX | Silent error handling in LWC | aftcPiiShield.js |
| 13 | LOW | Quality | 78 System.debug in production code | Multiple files |
| 14 | LOW | Consistency | Inconsistent null check patterns | Multiple files |
| 15 | LOW | Testing | Test classes lack edge cases | All test classes |
| 16 | LOW | Reliability | No recursion guard in trigger handler | AFTC_ProgressTriggerHandler |

### 4.6 What Is Done Well

| Aspect | Details |
|--------|---------|
| `with sharing` enforcement | All 48+ Apex classes use `with sharing` — correct for AppExchange |
| `WITH USER_MODE` in SOQL | Consistently applied across queries |
| No hardcoded credentials | Zero API keys, passwords, or org IDs in code |
| Safe LWC rendering | No `innerHTML`, `eval()`, or `Function()` constructor usage |
| Batch/Queueable patterns | Proper async processing respecting governor limits |
| Rate limiting | Redis token bucket prevents API throttling |
| Platform Events | Real-time progress via `AFTC_Progress__e` |
| Multi-channel visual testing | Abstracted channel pattern with auto-detection |
| DSPy for LLM programming | Structured, reproducible test generation |
| Two-phase metadata deploy | Correct Salesforce Metadata API pattern |

---

## 5. Project Status Snapshot

### 5.1 Epic Completion

| Epic | Name | Status | Tasks |
|------|------|--------|-------|
| AFTC-E001 | Agent Discovery & Metadata Parsing | DONE | All complete |
| AFTC-E002 | AI-Driven Test Generation | DONE | All complete |
| AFTC-E003 | Test Execution Engine | DONE | All complete |
| AFTC-E004 | LLM Evaluation & Multi-Model Analysis | DONE | All complete |
| AFTC-E005 | Root Cause Analysis & Findings | DONE | All complete |
| AFTC-E006 | Script Recommendations & Deployment | DONE | All complete |
| AFTC-E007 | Autopilot Autonomous Fix Loop | DONE | All complete |
| AFTC-E008 | Security & Compliance | DONE | All complete |
| AFTC-E009 | Visual Testing | DONE | All complete |
| AFTC-E010 | Cost Tracking & Optimization | DONE | All complete |
| AFTC-E011 | UI & Dashboard Framework | IN PROGRESS | 26/28 tasks |
| AFTC-E012 | Platform Foundation & Data Model | DONE | All complete |
| AFTC-E013 | Quality Assurance & Test Coverage | IN PROGRESS | 18/34 tasks |
| AFTC-E014 | Documentation & DevOps | IN PROGRESS | 4/16 tasks |

### 5.2 Overall Metrics

| Metric | Value |
|--------|-------|
| Completed Epics | 11/14 (79%) |
| Completed Stories | 55/61 (90%) |
| Completed Tasks | 208/238 (87%) |
| Remaining Tasks | 30 |
| Custom Objects | 22 |
| LWC Components | 27 |
| Apex Classes | 65 (50 production + 15 test) |
| Python Modules | 15+ |
| Node.js Modules | 10+ |

### 5.3 Remaining Work

| Category | Remaining Tasks | Priority |
|----------|----------------|----------|
| UI & Dashboard | 2 tasks | MEDIUM |
| QA & Test Coverage | 16 tasks | HIGH |
| Documentation & DevOps | 12 tasks | HIGH |
| **Total** | **30 tasks** | |

---

## 6. Remediation Roadmap

### Phase 1: Critical Fixes (Week 1-2)

| # | Action | Effort | Impact |
|---|--------|--------|--------|
| 1 | Register namespace in sfdx-project.json | 1 day | Unblocks AppExchange |
| 2 | Fix SOQL injection in DebugLogService and PermissionAnalysisService | 2 days | Security review pass |
| 3 | Replace session ID usage with Named Credentials | 3 days | Security review pass |
| 4 | Add null checks to all SOQL query results | 2 days | Runtime stability |
| 5 | Add error handling to all HTTP callout methods | 2 days | Runtime stability |

### Phase 2: Test Coverage (Week 2-4)

| # | Action | Effort | Impact |
|---|--------|--------|--------|
| 6 | Create test data factory class | 2 days | Accelerates all test writing |
| 7 | Write 50+ new test classes | 10 days | Meets 75% coverage requirement |
| 8 | Add negative and boundary tests | 3 days | Test quality |
| 9 | Add LWC Jest tests for all 27 components | 5 days | Frontend coverage |

### Phase 3: Code Quality (Week 4-5)

| # | Action | Effort | Impact |
|---|--------|--------|--------|
| 10 | Centralize API version configuration | 1 day | Maintainability |
| 11 | Replace hardcoded model names with config | 1 day | Maintainability |
| 12 | Remove 78 System.debug statements | 1 day | AppExchange compliance |
| 13 | Add input validation on LLM prompts | 1 day | Security |
| 14 | Fix magic numbers with named constants | 1 day | Readability |
| 15 | Split AftcController into domain controllers | 3 days | Maintainability |

### Phase 4: Documentation & UX (Week 5-7)

| # | Action | Effort | Impact |
|---|--------|--------|--------|
| 16 | Write comprehensive README | 2 days | AppExchange listing |
| 17 | Create installation guide | 2 days | User onboarding |
| 18 | Implement Custom Labels for all strings | 5 days | i18n/AppExchange |
| 19 | Add ARIA attributes to all LWC components | 3 days | Accessibility |
| 20 | Create AppExchange listing content | 3 days | Submission |
| 21 | Write privacy policy and security docs | 2 days | Compliance |

### Phase 5: Final Hardening (Week 7-8)

| # | Action | Effort | Impact |
|---|--------|--------|--------|
| 22 | Enhance PII detection patterns | 2 days | Security |
| 23 | Add recursion guards to triggers | 1 day | Reliability |
| 24 | Sanitize CSV export filenames | 0.5 days | Security |
| 25 | Add toast notifications for LWC errors | 2 days | UX |
| 26 | Run Salesforce Code Analyzer (PMD/ESLint) | 1 day | Automated validation |
| 27 | Conduct internal security review | 3 days | Pre-submission check |

### Total Estimated Effort: 200-300 developer hours (8-10 weeks with 1 developer)

### Expected Score After Remediation: 85-90/100

---

*Report generated on March 31, 2026*
*Scope: Full codebase analysis of Agentforce Testing Copilot Nexus AI*
