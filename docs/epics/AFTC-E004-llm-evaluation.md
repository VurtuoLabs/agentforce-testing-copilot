# AFTC-E004: LLM Evaluation & Multi-Model Analysis

> **Type:** Epic
> **Priority:** P1 - High
> **Status:** `DONE`
> **Progress:** 16/16 tasks complete

---

## Description

Evaluate test results using LLM-as-judge patterns across multiple providers (OpenAI, Anthropic, Google AI). Implements a novel judge pattern where multiple analyzer LLMs independently evaluate results, then a judge LLM selects the best assessment. Supports consensus scoring across providers.

---

## Features / Stories / Tasks

### AFTC-E004-F001: Single-LLM Evaluation

#### AFTC-E004-S001: As a tester, I want LLM-based pass/fail evaluation so the system catches nuanced failures beyond keyword matching

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E004-T001 | Build evaluation prompt with full test context | Task | — | `DONE` | `LLMTestEvaluationService.cls` |
| AFTC-E004-T002 | Parse LLM response into pass/fail with reasoning | Task | — | `DONE` | `LLMTestEvaluationService.cls` |
| AFTC-E004-T003 | Create async evaluation queueable | Task | — | `DONE` | `LLMEvalQueueable.cls` |
| AFTC-E004-T004 | Store evaluations in AFTC_LLM_Evaluation__c | Task | — | `DONE` | `LLMTestEvaluationService.cls` |

### AFTC-E004-F002: Multi-LLM Judge Pattern

#### AFTC-E004-S002: As a tester, I want multiple LLMs to analyze failures independently and a judge to pick the best analysis

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E004-T005 | Implement multi-analyzer LLM dispatch | Task | — | `DONE` | `LLMJudgeService.cls` |
| AFTC-E004-T006 | Build judge LLM selection logic | Task | — | `DONE` | `LLMJudgeService.cls` |
| AFTC-E004-T007 | Create async judge queueable | Task | — | `DONE` | `LLMJudgeQueueable.cls` |
| AFTC-E004-T008 | Build test suite-level judge service | Task | — | `DONE` | `LLMJudgeTestSuiteService.cls` |
| AFTC-E004-T009 | Create batch processor for suite-wide judging | Task | — | `DONE` | `LLMJudgeTestSuiteBatch.cls` |
| AFTC-E004-T010 | Build LLM Judge LWC component | Task | — | `DONE` | `lwc/aftcLlmJudge` |

### AFTC-E004-F003: Multi-Provider Consensus

#### AFTC-E004-S003: As a tester, I want to compare evaluations across OpenAI, Anthropic, and Google AI for consensus

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E004-T011 | Implement multi-provider evaluation dispatch | Task | — | `DONE` | `MultiLLMEvalService.cls` |
| AFTC-E004-T012 | Build consensus scoring algorithm | Task | — | `DONE` | `MultiLLMEvalService.cls` |
| AFTC-E004-T013 | Build Multi-LLM Review LWC component | Task | — | `DONE` | `lwc/aftcMultiLlmReview` |

### AFTC-E004-F004: LLM Model Configuration

#### AFTC-E004-S004: As an admin, I want to configure available LLM models so the platform uses the right providers

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E004-T014 | Create AFTC_LLM_Model__c object and fields | Task | — | `DONE` | `objects/AFTC_LLM_Model__c` |
| AFTC-E004-T015 | Create AFTC_LLM_Provider__mdt custom metadata type | Task | — | `DONE` | `objects/AFTC_LLM_Provider__mdt` |
| AFTC-E004-T016 | Build model options LWC utility module | Task | — | `DONE` | `lwc/modelOptions` |

---

## Acceptance Criteria

- [x] Single-LLM evaluation produces pass/fail with detailed reasoning
- [x] Multi-LLM judge pattern dispatches to 2+ analyzers and selects best via judge
- [x] Multi-provider consensus compares OpenAI, Anthropic, Google AI results
- [x] Results stored in AFTC_LLM_Evaluation__c with provider attribution
- [x] LLM models are configurable via AFTC_LLM_Model__c and AFTC_LLM_Provider__mdt

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E003 | Evaluates results from test execution |
| Depends on | AFTC-E012 | Requires named credentials (OpenAI, Anthropic, GoogleAI) |
| Required by | AFTC-E005 | Root cause analysis uses LLM evaluation outputs |
