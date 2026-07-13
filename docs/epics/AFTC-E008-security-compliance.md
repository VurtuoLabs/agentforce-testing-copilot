# AFTC-E008: Security & Compliance

> **Type:** Epic
> **Priority:** P1 - High
> **Status:** `DONE`
> **Progress:** 14/14 tasks complete

---

## Description

Provide security and compliance analysis capabilities: PII detection and masking in test data, field-level data sensitivity categorization (HIPAA, GDPR, PCI, COPPA, CCPA), and agent user permission auditing to verify the agent has only the access it needs.

---

## Features / Stories / Tasks

### AFTC-E008-F001: PII Detection & Masking

#### AFTC-E008-S001: As a compliance officer, I want PII automatically detected and masked in test inputs/outputs

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E008-T001 | Build regex-based PII detector (SSN, CC, email, phone, IP) | Task | — | `DONE` | `PIIDetectionService.cls` |
| AFTC-E008-T002 | Implement PII masking with configurable patterns | Task | — | `DONE` | `PIIDetectionService.cls` |
| AFTC-E008-T003 | Flag test results containing PII in agent responses | Task | — | `DONE` | `PIIDetectionService.cls` |
| AFTC-E008-T004 | Build PII Shield LWC component | Task | — | `DONE` | `lwc/aftcPiiShield` |

### AFTC-E008-F002: Field-Level Data Sensitivity

#### AFTC-E008-S002: As a compliance officer, I want fields touched by agent actions categorized by regulatory framework

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E008-T005 | Query agent action field references via Tooling API | Task | — | `DONE` | `FieldCategorizationService.cls` |
| AFTC-E008-T006 | Categorize fields by regulation (HIPAA, GDPR, PCI, COPPA, CCPA) | Task | — | `DONE` | `FieldCategorizationService.cls` |
| AFTC-E008-T007 | Store categorizations in AFTC_Field_Categorization__c | Task | — | `DONE` | `FieldCategorizationService.cls` |
| AFTC-E008-T008 | Build Field Categorization LWC component | Task | — | `DONE` | `lwc/aftcFieldCategorization` |

### AFTC-E008-F003: Permission Analysis

#### AFTC-E008-S003: As a security reviewer, I want to audit agent user permissions to verify least-privilege access

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E008-T009 | Query agent user profile and permission sets | Task | — | `DONE` | `PermissionAnalysisService.cls` |
| AFTC-E008-T010 | Compare required vs actual object/field permissions | Task | — | `DONE` | `PermissionAnalysisService.cls` |
| AFTC-E008-T011 | Identify over-provisioned and missing permissions | Task | — | `DONE` | `PermissionAnalysisService.cls` |
| AFTC-E008-T012 | Build Permission Analyzer LWC component | Task | — | `DONE` | `lwc/aftcPermissionAnalyzer` |

### AFTC-E008-F004: Controller Integration

#### AFTC-E008-S004: As a developer, I need AftcController methods for all security/compliance features

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E008-T013 | Wire PII detection methods to controller | Task | — | `DONE` | `AftcController.cls` |
| AFTC-E008-T014 | Wire field categorization and permission methods | Task | — | `DONE` | `AftcController.cls` |

---

## Acceptance Criteria

- [x] PII detected via regex for SSN, credit card, email, phone, IP address
- [x] PII masked with configurable replacement patterns
- [x] Test results flagged when agent responses contain PII
- [x] Fields categorized by HIPAA, GDPR, PCI, COPPA, CCPA applicability
- [x] Permission gaps (over/under-provisioned) identified and reported
- [x] All three compliance views available in dedicated LWC components

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E001 | Needs agent metadata to determine which objects/fields are accessed |
| Depends on | AFTC-E012 | Requires AFTC_Field_Categorization__c object |
