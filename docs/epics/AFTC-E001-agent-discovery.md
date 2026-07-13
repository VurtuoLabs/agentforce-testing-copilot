# AFTC-E001: Agent Discovery & Metadata Parsing

> **Type:** Epic
> **Priority:** P0 - Critical
> **Status:** `DONE`
> **Progress:** 12/12 tasks complete

---

## Description

Enable the platform to discover, sync, and parse Agentforce agents from the connected Salesforce org. Extracts BotDefinitions, BotVersions, GenAiPlugins (topics), GenAiFunctions (actions), guardrail instructions, and Agent Script content via the Tooling API and Metadata API.

---

## Features / Stories / Tasks

### AFTC-E001-F001: Agent Syncing & Parsing

#### AFTC-E001-S001: As a tester, I want to browse and sync Agentforce agents from my org so I can select which agent to test

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E001-T001 | Implement Tooling API query for BotDefinition records | Task | — | `DONE` | `AgentParserService.cls` |
| AFTC-E001-T002 | Parse BotVersion metadata (active/draft versions) | Task | — | `DONE` | `AgentParserService.cls` |
| AFTC-E001-T003 | Extract GenAiPlugins (topics) and GenAiFunctions (actions) | Task | — | `DONE` | `AgentParserService.cls` |
| AFTC-E001-T004 | Parse guardrail instructions from agent metadata | Task | — | `DONE` | `AgentParserService.cls` |
| AFTC-E001-T005 | Create AFTC_Agent__c records from parsed metadata | Task | — | `DONE` | `AftcController.cls` |
| AFTC-E001-T006 | Build Agent Explorer LWC component | Task | — | `DONE` | `lwc/aftcAgentExplorer` |

#### AFTC-E001-S002: As a tester, I want to retrieve Agent Script content so the system can analyze the agent's logic

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E001-T007 | Implement Metadata API retrieve for AiAuthoringBundle | Task | — | `DONE` | `MetadataScriptRetrieverService.cls` |
| AFTC-E001-T008 | Create async retrieve queueable for large payloads | Task | — | `DONE` | `MetadataScriptRetrieveQueueable.cls` |
| AFTC-E001-T009 | Build retrieve status polling queueable | Task | — | `DONE` | `MetadataScriptRetrievePollQueueable.cls` |
| AFTC-E001-T010 | Build scheduled polling fallback for long retrieves | Task | — | `DONE` | `MetadataScriptRetrievePollScheduled.cls` |

### AFTC-E001-F002: Metadata API Foundation

#### AFTC-E001-S003: As a developer, I need a SOAP Metadata API wrapper for deploy/retrieve operations

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E001-T011 | Integrate apex-mdapi wrapper (MetadataService) | Task | — | `DONE` | `MetadataService.cls` |
| AFTC-E001-T012 | Create session ID page for API authentication | Task | — | `DONE` | `AftcSessionId.page` |

---

## Acceptance Criteria

- [x] Agents are discovered via Tooling API and displayed in Agent Explorer
- [x] Topics, actions, and guardrails are parsed correctly from GenAiPlugin/GenAiFunction
- [x] Agent Script content is retrieved via Metadata API with async polling
- [x] Parsed agent data is persisted in AFTC_Agent__c records
- [x] Works with both standard and Agentforce (InternalCopilot) bot types

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E012 | Requires AFTC_Agent__c object and named credentials |
| Required by | AFTC-E002 | Test generation needs parsed agent metadata |
| Required by | AFTC-E006 | Script deploy needs Agent Script content |

---

## Technical Notes

- Models supported: GPT-4o, GPT-4.1, Claude Sonnet 4/4.5, Gemini 2.5 Flash/Pro
- Tooling API used for real-time metadata reads; Metadata API used for Agent Script bundle retrieval
- MetadataService is a ~13,500-line wrapper from FinancialForce/certinia apex-mdapi
