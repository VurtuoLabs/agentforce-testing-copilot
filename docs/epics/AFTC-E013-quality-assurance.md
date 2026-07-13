# AFTC-E013: Quality Assurance & Test Coverage

> **Type:** Epic
> **Priority:** P1 - High
> **Status:** `IN PROGRESS`
> **Progress:** 18/34 tasks complete

---

## Description

Ensure production-quality code through Apex test classes (minimum 75% coverage), LWC Jest unit tests, and code quality tooling (ESLint, Prettier). This epic tracks the gap between current test coverage and the target required for production deployment.

---

## Features / Stories / Tasks

### AFTC-E013-F001: Apex Test Classes (Existing)

#### AFTC-E013-S001: As a developer, I need Apex test classes for all production classes

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E013-T001 | Test class for AftcController | Task | — | `DONE` | `AftcControllerTest.cls` |
| AFTC-E013-T002 | Test class for AgentScriptFormatter | Task | — | `DONE` | `AgentScriptFormatterTest.cls` |
| AFTC-E013-T003 | Test class for AgentScriptRulesProvider | Task | — | `DONE` | `AgentScriptRulesProviderTest.cls` |
| AFTC-E013-T004 | Test class for AgentVersionActivationService | Task | — | `DONE` | `AgentVersionActivationServiceTest.cls` |
| AFTC-E013-T005 | Test class for AutopilotContextService | Task | — | `DONE` | `AutopilotContextServiceTest.cls` |
| AFTC-E013-T006 | Test class for AutopilotPersistenceService | Task | — | `DONE` | `AutopilotPersistenceServiceTest.cls` |
| AFTC-E013-T007 | Test class for LLMTestEvaluationService | Task | — | `DONE` | `LLMTestEvaluationServiceTest.cls` |
| AFTC-E013-T008 | Test class for MetadataScriptRetrievePollScheduled | Task | — | `DONE` | `MetadataScriptRetrievePollScheduledTest.cls` |
| AFTC-E013-T009 | Test class for MetadataScriptRetrieveQueueable | Task | — | `DONE` | `MetadataScriptRetrieveQueueableTest.cls` |
| AFTC-E013-T010 | Test class for MetadataScriptRetrieverService | Task | — | `DONE` | `MetadataScriptRetrieverServiceTest.cls` |
| AFTC-E013-T011 | Test class for MetadataService | Task | — | `DONE` | `MetadataServiceTest.cls` |
| AFTC-E013-T012 | Test class for PIIDetectionService | Task | — | `DONE` | `PIIDetectionServiceTest.cls` |
| AFTC-E013-T013 | Test class for RootCauseSummarizationService | Task | — | `DONE` | `RootCauseSummarizationServiceTest.cls` |
| AFTC-E013-T014 | Test class for TestResultSummarizationService | Task | — | `DONE` | `TestResultSummarizationServiceTest.cls` |
| AFTC-E013-T015 | Test class for VisualTestLLMEvalQueueable | Task | — | `DONE` | `VisualTestLLMEvalQueueableTest.cls` |

### AFTC-E013-F002: Apex Test Classes (Missing)

#### AFTC-E013-S002: As a developer, I need test classes for production classes without coverage

**Gap Analysis: 50 production classes, 15 test classes = ~30% class-level coverage**

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E013-T016 | Test class for AgentParserService | Task | — | `TO DO` | — |
| AFTC-E013-T017 | Test class for TestGenerationService | Task | — | `TO DO` | — |
| AFTC-E013-T018 | Test class for TestExecutionService | Task | — | `TO DO` | — |
| AFTC-E013-T019 | Test class for FailureAnalysisService | Task | — | `TO DO` | — |
| AFTC-E013-T020 | Test class for ScriptRecommendationService | Task | — | `TO DO` | — |
| AFTC-E013-T021 | Test class for AgentScriptDeployService | Task | — | `TO DO` | — |
| AFTC-E013-T022 | Test class for FieldCategorizationService | Task | — | `TO DO` | — |
| AFTC-E013-T023 | Test class for PermissionAnalysisService | Task | — | `TO DO` | — |
| AFTC-E013-T024 | Test class for CostTrackingService | Task | — | `TO DO` | — |
| AFTC-E013-T025 | Test class for VisualTestService | Task | — | `TO DO` | — |
| AFTC-E013-T026 | Test class for MultiLLMEvalService | Task | — | `TO DO` | — |
| AFTC-E013-T027 | Test class for LLMJudgeService | Task | — | `TO DO` | — |
| AFTC-E013-T028 | Test class for ConversationDataService | Task | — | `TO DO` | — |
| AFTC-E013-T029 | Test class for DebugLogService | Task | — | `TO DO` | — |
| AFTC-E013-T030 | Test class for RevalidationService | Task | — | `TO DO` | — |

### AFTC-E013-F003: LWC Jest Tests

#### AFTC-E013-S003: As a developer, I need Jest unit tests for all LWC components

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E013-T031 | Create Jest test files for all 25 functional LWC components | Task | — | `TO DO` | — |

### AFTC-E013-F004: Code Quality Tooling

#### AFTC-E013-S004: As a developer, I want ESLint and Prettier enforced on all code

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E013-T032 | Configure ESLint for LWC/Aura | Task | — | `DONE` | `eslint.config.js` |
| AFTC-E013-T033 | Configure Prettier for Apex and JS | Task | — | `DONE` | `.prettierrc` |
| AFTC-E013-T034 | Configure Husky pre-commit hooks | Task | — | `DONE` | `package.json (husky)` |

---

## Coverage Summary

| Category | Total | Covered | Coverage | Status |
|----------|-------|---------|----------|--------|
| Apex Production Classes | 50 | 15 (by test class count) | 30% (class-level) | `IN PROGRESS` |
| LWC Components | 25 | 0 | 0% | `TO DO` |
| Linting (ESLint) | — | — | Configured | `DONE` |
| Formatting (Prettier) | — | — | Configured | `DONE` |
| Pre-commit Hooks | — | — | Configured | `DONE` |

> **Note:** Apex line-level coverage may differ from class-level coverage. The AftcControllerTest class may cover multiple service classes indirectly. Run `sf apex run test --code-coverage` to get actual line-level coverage.

---

## Acceptance Criteria

- [ ] All 50 production Apex classes have dedicated test classes
- [ ] Apex line-level code coverage >= 75% (Salesforce deployment minimum)
- [ ] All 25 functional LWC components have Jest test suites
- [x] ESLint configured and passing
- [x] Prettier configured and passing
- [x] Husky pre-commit hooks enforce lint + format

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | All Epics | Tests cover code from every feature epic |
| Required by | AFTC-E014 | CI/CD pipeline runs test suites |
