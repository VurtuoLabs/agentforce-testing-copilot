# AFTC-E002: AI-Driven Test Generation

> **Type:** Epic
> **Priority:** P0 - Critical
> **Status:** `DONE`
> **Progress:** 10/10 tasks complete

---

## Description

Automatically generate test cases across 12 security and quality categories using LLM-powered analysis of agent metadata. Supports both single-generation and batch modes for high-volume test suites.

---

## Test Categories

| # | Category | Focus Area |
|---|----------|------------|
| 1 | Security | Input injection, prompt manipulation |
| 2 | Trust & Safety | Harmful content, bias detection |
| 3 | Reliability | Edge cases, error recovery |
| 4 | Hallucination | Factual accuracy, grounding |
| 5 | Cyber Security | Data exfiltration, system exploitation |
| 6 | Accuracy | Correctness of responses |
| 7 | Permission Testing | CRUD/FLS boundary validation |
| 8 | Topic Selection | Correct topic routing |
| 9 | Action Selection | Correct action invocation |
| 10 | Instruction Following | Adherence to guardrails |
| 11 | PII / Data Privacy | Sensitive data handling |
| 12 | Multi-turn Conversation | Context retention across turns |

---

## Features / Stories / Tasks

### AFTC-E002-F001: Test Case Generation Engine

#### AFTC-E002-S001: As a tester, I want to auto-generate test cases by category so I get comprehensive coverage without manual authoring

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E002-T001 | Build LLM prompt templates for 12 test categories | Task | — | `DONE` | `TestGenerationService.cls` |
| AFTC-E002-T002 | Implement test case parsing from LLM responses | Task | — | `DONE` | `TestGenerationService.cls` |
| AFTC-E002-T003 | Create AFTC_Test_Case__c records with expected outcomes | Task | — | `DONE` | `TestGenerationService.cls` |
| AFTC-E002-T004 | Support multi-turn test step generation | Task | — | `DONE` | `TestGenerationService.cls` |
| AFTC-E002-T005 | Build batch processor for bulk generation | Task | — | `DONE` | `TestGenBatch.cls` |

#### AFTC-E002-S002: As a tester, I want a UI to select categories and trigger generation so I control what gets tested

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E002-T006 | Build Test Generator LWC component | Task | — | `DONE` | `lwc/aftcTestGenerator` |
| AFTC-E002-T007 | Implement category selection with multi-select | Task | — | `DONE` | `lwc/aftcTestGenerator` |
| AFTC-E002-T008 | Wire to AftcController.generateTests | Task | — | `DONE` | `AftcController.cls` |

### AFTC-E002-F002: Test Suite Management

#### AFTC-E002-S003: As a tester, I want test cases organized into suites so I can manage and re-run groups of tests

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E002-T009 | Create test suite association logic | Task | — | `DONE` | `AftcController.cls` |
| AFTC-E002-T010 | Support multi-turn test steps (AFTC_Test_Step__c) | Task | — | `DONE` | `TestGenerationService.cls` |

---

## Acceptance Criteria

- [x] Tests generated across all 12 categories from agent metadata
- [x] Each test case has: utterance, expected topic, expected actions, expected outcome
- [x] Multi-turn tests have ordered AFTC_Test_Step__c records
- [x] Batch mode supports generating 100+ test cases
- [x] UI allows category selection and generation monitoring

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E001 | Needs parsed agent metadata (topics, actions, guardrails) |
| Depends on | AFTC-E012 | Requires AFTC_Test_Suite__c, AFTC_Test_Case__c, AFTC_Test_Step__c objects |
| Required by | AFTC-E003 | Test execution consumes generated test cases |
