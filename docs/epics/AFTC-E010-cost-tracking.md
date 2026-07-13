# AFTC-E010: Cost Tracking & Optimization

> **Type:** Epic
> **Priority:** P2 - Medium
> **Status:** `DONE`
> **Progress:** 6/6 tasks complete

---

## Description

Track token usage and estimated costs across test runs, LLM evaluations, and recommendation generation. Provides "Smart Run" vs "Full Run" cost comparison to help users optimize their testing budget.

---

## Features / Stories / Tasks

### AFTC-E010-F001: Cost Tracking Engine

#### AFTC-E010-S001: As a manager, I want to see how much each test run costs in LLM tokens and dollars

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E010-T001 | Track input/output token counts per operation | Task | — | `DONE` | `CostTrackingService.cls` |
| AFTC-E010-T002 | Calculate estimated cost from token counts and rates | Task | — | `DONE` | `CostTrackingService.cls` |
| AFTC-E010-T003 | Store cost records in AFTC_Cost_Record__c | Task | — | `DONE` | `CostTrackingService.cls` |
| AFTC-E010-T004 | Support Smart vs Full run cost comparison | Task | — | `DONE` | `CostTrackingService.cls` |

### AFTC-E010-F002: Cost Optimization UI

#### AFTC-E010-S002: As a manager, I want a dashboard showing cost trends and optimization suggestions

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E010-T005 | Build Cost Optimizer LWC component | Task | — | `DONE` | `lwc/aftcCostOptimizer` |
| AFTC-E010-T006 | Wire cost data to AftcController methods | Task | — | `DONE` | `AftcController.cls` |

---

## Acceptance Criteria

- [x] Token usage tracked per test run (input tokens, output tokens)
- [x] Cost calculated using configurable per-token rates
- [x] Smart Run vs Full Run comparison shows potential savings
- [x] Cost records stored per run in AFTC_Cost_Record__c
- [x] Cost Optimizer UI displays trends and optimization insights

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E003 | Tracks costs during test execution |
| Depends on | AFTC-E004 | Tracks costs during LLM evaluation |
| Depends on | AFTC-E012 | Requires AFTC_Cost_Record__c and AFTC_Config__mdt for rates |
