# AFTC-E009: Visual Testing

> **Type:** Epic
> **Priority:** P2 - Medium
> **Status:** `DONE`
> **Progress:** 14/14 tasks complete

---

## Description

Browser-based visual testing of Agentforce agents via an external Heroku-hosted Playwright service. Captures screenshots, runs visual assertions, and evaluates visual test results via LLM. Supports both Messaging for Web and Experience Cloud agent channels.

---

## Architecture

```
Salesforce Org (AFTC)
  │
  ├── VisualTestService.cls ──HTTP──> Heroku Visual Test Service
  │                                    ├── Playwright browser automation
  │                                    ├── OAuth 2.0 login to org
  │                                    ├── Screenshot capture
  │                                    └── Results API
  │
  ├── VisualRunBatch.cls        (parallel visual runs)
  ├── VisualRunPollQueueable.cls (status polling)
  └── VisualTestLLMEvalQueueable.cls (LLM evaluation of screenshots)
```

---

## Features / Stories / Tasks

### AFTC-E009-F001: Visual Test Service Integration

#### AFTC-E009-S001: As a tester, I want to run visual tests that capture agent UI screenshots for validation

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E009-T001 | Build HTTP callout to Heroku visual test service | Task | — | `DONE` | `VisualTestService.cls` |
| AFTC-E009-T002 | Build visual test results API layer | Task | — | `DONE` | `VisualTestResultsAPI.cls` |
| AFTC-E009-T003 | Create batch processor for parallel visual runs | Task | — | `DONE` | `VisualRunBatch.cls` |
| AFTC-E009-T004 | Create status polling queueable | Task | — | `DONE` | `VisualRunPollQueueable.cls` |
| AFTC-E009-T005 | Create scheduled polling fallback | Task | — | `DONE` | `VisualRunPollScheduled.cls` |

#### AFTC-E009-S002: As a tester, I want visual test results evaluated by an LLM for nuanced pass/fail

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E009-T006 | Build LLM evaluation queueable for visual results | Task | — | `DONE` | `VisualTestLLMEvalQueueable.cls` |

### AFTC-E009-F002: Visual Results UI

#### AFTC-E009-S003: As a tester, I want to view screenshots and visual test results in the app

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E009-T007 | Build Visual Test Results LWC component | Task | — | `DONE` | `lwc/aftcVisualTestResults` |
| AFTC-E009-T008 | Display screenshots with pass/fail overlay | Task | — | `DONE` | `lwc/aftcVisualTestResults` |

### AFTC-E009-F003: Heroku Service (External)

#### AFTC-E009-S004: As a DevOps engineer, I want the visual test service deployed on Heroku with Playwright

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E009-T009 | Build Playwright test runner service | Task | — | `DONE` | `visual-test-service/` |
| AFTC-E009-T010 | Implement OAuth 2.0 client credentials login | Task | — | `DONE` | `visual-test-service/` |
| AFTC-E009-T011 | Build results viewer web UI | Task | — | `DONE` | `visual-test-service/` |
| AFTC-E009-T012 | Configure Heroku deployment (buildpack, Procfile) | Task | — | `DONE` | `visual-test-service/` |
| AFTC-E009-T013 | Create Named Credential for visual test service | Task | — | `DONE` | `namedCredentials/AFTC_Visual_Test_Service` |
| AFTC-E009-T014 | Create Custom Metadata config record | Task | — | `DONE` | `customMetadata/AFTC_Config.Visual_Test_Service` |

---

## Acceptance Criteria

- [x] Visual tests trigger Playwright runs on Heroku via HTTP callout
- [x] Screenshots captured and returned to Salesforce
- [x] Visual results evaluated by LLM for UI-level pass/fail
- [x] Batch execution supports running multiple visual tests in parallel
- [x] Results displayed in Visual Test Results LWC with screenshot viewer
- [x] Named Credential and Custom Metadata configured for service connection

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E003 | Extends test execution with visual channel |
| Depends on | AFTC-E012 | Requires Named Credential, Custom Metadata record |
