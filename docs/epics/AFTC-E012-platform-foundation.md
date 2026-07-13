# AFTC-E012: Platform Foundation & Data Model

> **Type:** Epic
> **Priority:** P0 - Critical
> **Status:** `DONE`
> **Progress:** 28/28 tasks complete

---

## Description

Establish the complete Salesforce platform foundation: custom objects, custom metadata types, platform events, permission sets, named credentials, remote site settings, and the Lightning App configuration. This epic is the prerequisite for all other epics.

---

## Features / Stories / Tasks

### AFTC-E012-F001: Core Data Model

#### AFTC-E012-S001: As a developer, I need custom objects to persist agent, test, and result data

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E012-T001 | Create AFTC_Agent__c (9 fields) | Task | — | `DONE` | `objects/AFTC_Agent__c` |
| AFTC-E012-T002 | Create AFTC_Test_Suite__c (4 fields) | Task | — | `DONE` | `objects/AFTC_Test_Suite__c` |
| AFTC-E012-T003 | Create AFTC_Test_Case__c (14 fields) | Task | — | `DONE` | `objects/AFTC_Test_Case__c` |
| AFTC-E012-T004 | Create AFTC_Test_Run__c (22 fields) | Task | — | `DONE` | `objects/AFTC_Test_Run__c` |
| AFTC-E012-T005 | Create AFTC_Test_Result__c (28 fields) | Task | — | `DONE` | `objects/AFTC_Test_Result__c` |
| AFTC-E012-T006 | Create AFTC_Test_Step__c (8 fields) | Task | — | `DONE` | `objects/AFTC_Test_Step__c` |
| AFTC-E012-T007 | Create AFTC_Turn_Result__c (11 fields) | Task | — | `DONE` | `objects/AFTC_Turn_Result__c` |

#### AFTC-E012-S002: As a developer, I need objects for analysis, findings, and recommendations

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E012-T008 | Create AFTC_Finding__c (13 fields) | Task | — | `DONE` | `objects/AFTC_Finding__c` |
| AFTC-E012-T009 | Create AFTC_Recommendation__c (13 fields) | Task | — | `DONE` | `objects/AFTC_Recommendation__c` |
| AFTC-E012-T010 | Create AFTC_Script_Change__c (9 fields) | Task | — | `DONE` | `objects/AFTC_Script_Change__c` |
| AFTC-E012-T011 | Create AFTC_Script_Snapshot__c (4 fields) | Task | — | `DONE` | `objects/AFTC_Script_Snapshot__c` |
| AFTC-E012-T012 | Create AFTC_LLM_Evaluation__c (8 fields) | Task | — | `DONE` | `objects/AFTC_LLM_Evaluation__c` |
| AFTC-E012-T013 | Create AFTC_LLM_Model__c (4 fields) | Task | — | `DONE` | `objects/AFTC_LLM_Model__c` |
| AFTC-E012-T014 | Create AFTC_Cost_Record__c (6 fields) | Task | — | `DONE` | `objects/AFTC_Cost_Record__c` |
| AFTC-E012-T015 | Create AFTC_Field_Categorization__c (12 fields) | Task | — | `DONE` | `objects/AFTC_Field_Categorization__c` |

#### AFTC-E012-S003: As a developer, I need autopilot-specific objects

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E012-T016 | Create AFTC_Autopilot_Run__c (14 fields) | Task | — | `DONE` | `objects/AFTC_Autopilot_Run__c` |
| AFTC-E012-T017 | Create AFTC_Autopilot_Iteration__c (11 fields) | Task | — | `DONE` | `objects/AFTC_Autopilot_Iteration__c` |
| AFTC-E012-T018 | Create AFTC_Autopilot_Log__c (5 fields) | Task | — | `DONE` | `objects/AFTC_Autopilot_Log__c` |
| AFTC-E012-T019 | Create AFTC_Deploy_Staging__c (placeholder) | Task | — | `DONE` | `objects/AFTC_Deploy_Staging__c` |

### AFTC-E012-F002: Custom Metadata & Platform Events

#### AFTC-E012-S004: As an admin, I need custom metadata types for app configuration

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E012-T020 | Create AFTC_Config__mdt (6 fields) | Task | — | `DONE` | `objects/AFTC_Config__mdt` |
| AFTC-E012-T021 | Create AFTC_LLM_Provider__mdt (5 fields) | Task | — | `DONE` | `objects/AFTC_LLM_Provider__mdt` |
| AFTC-E012-T022 | Create AFTC_Progress__e platform event (5 fields) | Task | — | `DONE` | `objects/AFTC_Progress__e` |

### AFTC-E012-F003: Security & Access

#### AFTC-E012-S005: As an admin, I need permission sets for role-based access control

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E012-T023 | Create AFTC_Admin permission set (full access) | Task | — | `DONE` | `permissionsets/AFTC_Admin.permissionset` |
| AFTC-E012-T024 | Create AFTC_Tester permission set | Task | — | `DONE` | `permissionsets/AFTC_Tester.permissionset` |
| AFTC-E012-T025 | Create AFTC_Viewer permission set (read-only) | Task | — | `DONE` | `permissionsets/AFTC_Viewer.permissionset` |
| AFTC-E012-T026 | Create AFTC_AutomatedProcess permission set | Task | — | `DONE` | `permissionsets/AFTC_AutomatedProcess.permissionset` |

### AFTC-E012-F004: External Connections

#### AFTC-E012-S006: As a developer, I need named credentials for LLM provider APIs

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E012-T027 | Create named credentials (OpenAI, Anthropic, GoogleAI, Visual Test) | Task | — | `DONE` | `namedCredentials/AFTC_*.namedCredential` |
| AFTC-E012-T028 | Create remote site setting for Metadata API | Task | — | `DONE` | `remoteSiteSettings/AFTC_Metadata_API.remoteSiteSetting` |

---

## Data Model Diagram

```
AFTC_Agent__c
  │
  ├── 1:N ── AFTC_Test_Suite__c
  │            │
  │            ├── 1:N ── AFTC_Test_Case__c
  │            │            │
  │            │            └── 1:N ── AFTC_Test_Step__c
  │            │
  │            └── 1:N ── AFTC_Test_Run__c
  │                         │
  │                         ├── 1:N ── AFTC_Test_Result__c
  │                         │            │
  │                         │            ├── 1:N ── AFTC_Turn_Result__c
  │                         │            └── 1:N ── AFTC_LLM_Evaluation__c
  │                         │
  │                         ├── 1:N ── AFTC_Finding__c
  │                         │            │
  │                         │            └── 1:N ── AFTC_Recommendation__c
  │                         │
  │                         └── 1:1 ── AFTC_Cost_Record__c
  │
  ├── 1:N ── AFTC_Script_Change__c
  │            └── 1:N ── AFTC_Script_Snapshot__c
  │
  ├── 1:N ── AFTC_Field_Categorization__c
  │
  └── 1:N ── AFTC_Autopilot_Run__c
               │
               ├── 1:N ── AFTC_Autopilot_Iteration__c
               └── 1:N ── AFTC_Autopilot_Log__c

Config Objects (standalone):
  AFTC_Config__mdt
  AFTC_LLM_Provider__mdt
  AFTC_LLM_Model__c
  AFTC_Deploy_Staging__c

Events:
  AFTC_Progress__e
```

---

## Acceptance Criteria

- [x] All 19 objects created with appropriate field types and relationships
- [x] Custom metadata types configured for app and LLM provider settings
- [x] Platform event enables real-time progress communication
- [x] 4 permission sets cover Admin, Tester, Viewer, and AutomatedProcess roles
- [x] Named credentials configured for all 3 LLM providers + visual test service
- [x] All objects have list views for basic browsing

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Required by | All Epics | Every epic depends on the data model and platform config |
