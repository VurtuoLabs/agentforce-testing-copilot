# AFTC-E006: Script Recommendations & Deployment

> **Type:** Epic
> **Priority:** P0 - Critical
> **Status:** `DONE`
> **Progress:** 22/22 tasks complete

---

## Description

Generate Agent Script improvement recommendations from analysis findings using LLM, deploy changes to the org via Metadata API (AiAuthoringBundle), activate draft versions via Tooling API, and re-run previously-failed tests to verify the fix. This is the core "close the loop" capability.

---

## Features / Stories / Tasks

### AFTC-E006-F001: Recommendation Generation

#### AFTC-E006-S001: As a tester, I want AI-generated script fix recommendations based on findings

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E006-T001 | Build recommendation prompt with finding context | Task | — | `DONE` | `ScriptRecommendationService.cls` |
| AFTC-E006-T002 | Parse recommendations with before/after diffs | Task | — | `DONE` | `ScriptRecommendationService.cls` |
| AFTC-E006-T003 | Create AFTC_Recommendation__c records | Task | — | `DONE` | `ScriptRecommendationService.cls` |
| AFTC-E006-T004 | Create async recommendation queueable | Task | — | `DONE` | `RecommendQueueable.cls` |
| AFTC-E006-T005 | Build step logging for recommendation progress | Task | — | `DONE` | `RecommendationStepLogger.cls` |

#### AFTC-E006-S002: As a tester, I want a UI to review recommendations and approve them before deployment

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E006-T006 | Build Script Recommender LWC component | Task | — | `DONE` | `lwc/aftcScriptRecommender` |
| AFTC-E006-T007 | Build Script Viewer LWC for current script display | Task | — | `DONE` | `lwc/aftcScriptViewer` |
| AFTC-E006-T008 | Build Diff Viewer LWC for before/after comparison | Task | — | `DONE` | `lwc/aftcDiffViewer` |

### AFTC-E006-F002: Metadata API Deployment

#### AFTC-E006-S003: As a tester, I want approved recommendations deployed to the agent automatically

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E006-T009 | Implement AiAuthoringBundle deploy via Metadata API | Task | — | `DONE` | `AgentScriptDeployService.cls` |
| AFTC-E006-T010 | Build deploy package constructor (zip, package.xml) | Task | — | `DONE` | `AgentScriptMetadataDeployer.cls` |
| AFTC-E006-T011 | Support ReplaceSection and DeployFullScript modes | Task | — | `DONE` | `AgentScriptDeployService.cls` |
| AFTC-E006-T012 | Create deploy status polling queueable | Task | — | `DONE` | `AgentScriptDeployPollQueueable.cls` |
| AFTC-E006-T013 | Create deploy status polling scheduled job | Task | — | `DONE` | `AgentScriptDeployPollScheduled.cls` |
| AFTC-E006-T014 | Take script snapshot before deploy | Task | — | `DONE` | `DeploySnapshotQueueable.cls` |
| AFTC-E006-T015 | Create AFTC_Script_Change__c records | Task | — | `DONE` | `AgentScriptDeployService.cls` |

#### AFTC-E006-S004: As a tester, I want draft agent versions activated after deployment

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E006-T016 | Implement BotVersion activation via Tooling API | Task | — | `DONE` | `AgentVersionActivationService.cls` |

### AFTC-E006-F003: Script Formatting & Validation

#### AFTC-E006-S005: As a developer, I need Agent Script formatting and validation rules

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E006-T017 | Build Agent Script formatter (2-space indent) | Task | — | `DONE` | `AgentScriptFormatter.cls` |
| AFTC-E006-T018 | Load formatting rules from static resource | Task | — | `DONE` | `AgentScriptRulesProvider.cls` |
| AFTC-E006-T019 | Create AgentScriptRules.txt static resource | Task | — | `DONE` | `staticresources/AgentScriptRules.resource` |

### AFTC-E006-F004: Revalidation

#### AFTC-E006-S006: As a tester, I want to re-run failed tests after a deploy to verify the fix worked

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E006-T020 | Build revalidation service for post-deploy retesting | Task | — | `DONE` | `RevalidationService.cls` |
| AFTC-E006-T021 | Filter to only previously-failed test cases | Task | — | `DONE` | `RevalidationService.cls` |
| AFTC-E006-T022 | Compare pre/post results for regression detection | Task | — | `DONE` | `RevalidationService.cls` |

---

## Acceptance Criteria

- [x] Recommendations generated with specific before/after script diffs
- [x] Reviewer can inspect diff, approve, or reject recommendations
- [x] Approved recommendations deployed via Metadata API (AiAuthoringBundle)
- [x] Deploy uses existing bundle name (not a new name) to update, not create
- [x] Draft versions activated via Tooling API
- [x] Script snapshots taken before each deploy for rollback reference
- [x] Revalidation re-runs only failed tests and compares results

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E001 | Needs Agent Script content for diff generation |
| Depends on | AFTC-E005 | Recommendations driven by analysis findings |
| Required by | AFTC-E007 | Autopilot chains recommend -> deploy -> revalidate |

---

## Technical Notes

- See [Agent Deployment Issues](../agent%20deployment%20issues.md) for 14 documented deployment pitfalls
- Deploy targets AiAuthoringBundle without `<target>` when no draft exists
- Must use existing bundle name from `getTargetBundleNameForDeploy` to avoid creating duplicate agents
