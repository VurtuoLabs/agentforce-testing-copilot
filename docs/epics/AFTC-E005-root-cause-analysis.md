# AFTC-E005: Root Cause Analysis & Findings

> **Type:** Epic
> **Priority:** P1 - High
> **Status:** `DONE`
> **Progress:** 12/12 tasks complete

---

## Description

Cluster test failures, perform LLM-powered root cause analysis, and generate structured findings (AFTC_Finding__c). Includes summarization services for both root causes and test results to handle large payloads within LLM prompt limits.

---

## Features / Stories / Tasks

### AFTC-E005-F001: Failure Analysis Engine

#### AFTC-E005-S001: As a tester, I want the system to cluster failures and identify root causes so I know what to fix

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E005-T001 | Implement failure clustering algorithm | Task | — | `DONE` | `FailureAnalysisService.cls` |
| AFTC-E005-T002 | Build LLM prompt for root cause identification | Task | — | `DONE` | `FailureAnalysisService.cls` |
| AFTC-E005-T003 | Parse findings into AFTC_Finding__c records | Task | — | `DONE` | `FailureAnalysisService.cls` |
| AFTC-E005-T004 | Create async analysis queueable | Task | — | `DONE` | `AnalysisQueueable.cls` |

### AFTC-E005-F002: Summarization Services

#### AFTC-E005-S002: As a developer, I need summarization for large payloads so LLM prompts stay within token limits

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E005-T005 | Build chunked root cause summarization | Task | — | `DONE` | `RootCauseSummarizationService.cls` |
| AFTC-E005-T006 | Build chunked test result summarization | Task | — | `DONE` | `TestResultSummarizationService.cls` |

### AFTC-E005-F003: Results Analysis UI

#### AFTC-E005-S003: As a tester, I want to review analysis results with pass/fail breakdowns and finding details

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E005-T007 | Build Result Analyzer LWC component | Task | — | `DONE` | `lwc/aftcResultAnalyzer` |
| AFTC-E005-T008 | Build markdown display component for findings | Task | — | `DONE` | `lwc/aftcMarkdownDisplay` |
| AFTC-E005-T009 | Build call tree node component for hierarchy | Task | — | `DONE` | `lwc/aftcCallTreeNode` |

### AFTC-E005-F004: Debug Log Integration

#### AFTC-E005-S004: As a developer, I want to capture debug logs during test runs for deeper troubleshooting

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E005-T010 | Implement debug log capture via Tooling API | Task | — | `DONE` | `DebugLogService.cls` |
| AFTC-E005-T011 | Build Debug Analyzer LWC component | Task | — | `DONE` | `lwc/aftcDebugAnalyzer` |
| AFTC-E005-T012 | Wire to AftcController debug log methods | Task | — | `DONE` | `AftcController.cls` |

---

## Acceptance Criteria

- [x] Failed test results are clustered by failure pattern
- [x] LLM generates structured root cause analysis per cluster
- [x] Findings stored in AFTC_Finding__c with severity, category, and description
- [x] Large payloads chunked and summarized to fit LLM context windows
- [x] Debug logs captured and displayed for troubleshooting
- [x] Results Analyzer UI shows pass/fail breakdown with drill-down

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E003 | Analyzes test results from execution |
| Depends on | AFTC-E004 | Uses LLM evaluation outputs for deeper analysis |
| Required by | AFTC-E006 | Findings drive script recommendations |
