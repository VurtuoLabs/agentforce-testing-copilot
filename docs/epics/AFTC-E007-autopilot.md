# AFTC-E007: Autopilot Autonomous Fix Loop

> **Type:** Epic
> **Priority:** P1 - High
> **Status:** `DONE`
> **Progress:** 12/12 tasks complete

---

## Description

A fully autonomous test-analyze-recommend-deploy-revalidate loop that iteratively improves agent scripts without human intervention. Each iteration runs the pipeline end-to-end, detects regressions, and decides whether to continue based on improvement metrics.

---

## Autopilot Pipeline

```
Start Autopilot Run
  │
  ├──> Iteration N
  │     ├── Execute test suite
  │     ├── Analyze failures (root cause)
  │     ├── Generate recommendations
  │     ├── Deploy script changes
  │     ├── Revalidate (re-run failed tests)
  │     ├── Compare: improved? regressed? same?
  │     └── Decision: continue or stop
  │
  ├──> Iteration N+1 (if improved, more failures remain)
  │     └── ... (repeat)
  │
  └──> Stop (all pass, max iterations, or regression detected)
```

---

## Features / Stories / Tasks

### AFTC-E007-F001: Autopilot Engine

#### AFTC-E007-S001: As a tester, I want an autonomous loop that tests, fixes, and retests the agent until it passes

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E007-T001 | Build iteration context service (history, regressions) | Task | — | `DONE` | `AutopilotContextService.cls` |
| AFTC-E007-T002 | Summarize previous fixes for next iteration context | Task | — | `DONE` | `AutopilotContextService.cls` |
| AFTC-E007-T003 | Detect regressions across iterations | Task | — | `DONE` | `AutopilotContextService.cls` |
| AFTC-E007-T004 | Build continuation queueable for chaining iterations | Task | — | `DONE` | `AutopilotContinuationQueueable.cls` |

#### AFTC-E007-S002: As a tester, I want autopilot state persisted so I can resume or review runs

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E007-T005 | Persist autopilot run state (AFTC_Autopilot_Run__c) | Task | — | `DONE` | `AutopilotPersistenceService.cls` |
| AFTC-E007-T006 | Persist iteration results (AFTC_Autopilot_Iteration__c) | Task | — | `DONE` | `AutopilotPersistenceService.cls` |
| AFTC-E007-T007 | Create structured log entries (AFTC_Autopilot_Log__c) | Task | — | `DONE` | `AutopilotPersistenceService.cls` |

### AFTC-E007-F002: Test Team UI

#### AFTC-E007-S003: As a tester, I want a "Test Team" UI to start, monitor, and review autopilot runs

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E007-T008 | Build Test Team LWC component | Task | — | `DONE` | `lwc/aftcTestTeam` |
| AFTC-E007-T009 | Display iteration timeline with pass/fail trends | Task | — | `DONE` | `lwc/aftcTestTeam` |
| AFTC-E007-T010 | Show per-iteration changes and impact | Task | — | `DONE` | `lwc/aftcTestTeam` |

### AFTC-E007-F003: Controller Integration

#### AFTC-E007-S004: As a developer, I need AftcController methods for autopilot operations

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E007-T011 | Wire start/stop/status autopilot methods | Task | — | `DONE` | `AftcController.cls` |
| AFTC-E007-T012 | Wire iteration detail retrieval methods | Task | — | `DONE` | `AftcController.cls` |

---

## Acceptance Criteria

- [x] Autopilot runs the full pipeline: test -> analyze -> recommend -> deploy -> revalidate
- [x] Each iteration persisted with results, changes, and logs
- [x] Regression detection stops the loop if changes make things worse
- [x] Maximum iteration limit prevents runaway loops
- [x] Test Team UI shows full iteration history with trends
- [x] Previous iteration context fed into next iteration's recommendations

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E003 | Uses test execution engine |
| Depends on | AFTC-E005 | Uses analysis engine |
| Depends on | AFTC-E006 | Uses recommendation and deploy engine |
