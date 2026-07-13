# AFTC Project Tracker

> **Project:** Agentforce Testing Copilot (AFTC)
> **Key:** AFTC
> **API Version:** 65.0
> **Source:** `force-app/main/default`
> **Last Updated:** 2026-03-31

---

## Status Legend

| Icon | Status | Description |
|------|--------|-------------|
| `DONE` | Done | Implemented, reviewed, and merged |
| `IN PROGRESS` | In Progress | Actively being worked on |
| `TO DO` | To Do | Planned, not yet started |
| `BLOCKED` | Blocked | Waiting on dependency or decision |

---

## Dashboard

### Progress Summary

| Metric | Count |
|--------|-------|
| Total Epics | 14 |
| Epics Done | 11 |
| Epics In Progress | 3 |
| Total Stories | 61 |
| Stories Done | 54 |
| Stories In Progress | 1 |
| Stories To Do | 6 |
| Total Tasks | 238 |
| Tasks Done | 209 |
| Tasks To Do | 29 |

### Component Inventory

| Component Type | Count | Status |
|----------------|-------|--------|
| Apex Classes (Production) | 50 | `DONE` |
| Apex Classes (Test) | 15 | `IN PROGRESS` |
| LWC Components | 27 | `DONE` |
| Custom Objects | 19 | `DONE` |
| Custom Metadata Types | 2 | `DONE` |
| Platform Events | 1 | `DONE` |
| Permission Sets | 4 | `DONE` |
| Named Credentials | 4 | `DONE` |
| Flexipages | 17 | `DONE` |
| Layouts | 18 | `DONE` |
| Tabs | 9 | `DONE` |
| Static Resources | 3 | `DONE` |
| Triggers | 1 | `DONE` |
| Visualforce Pages | 1 | `DONE` |
| Remote Site Settings | 3 | `DONE` |
| Lightning App | 1 | `DONE` |
| Event Subscriber Config | 1 | `DONE` |
| LWC Jest Tests | 0 | `TO DO` |

---

## Epic Index

| ID | Epic | Priority | Status | Progress | Epic Doc |
|----|------|----------|--------|----------|----------|
| AFTC-E001 | Agent Discovery & Metadata Parsing | P0 - Critical | `DONE` | 12/12 | [Detail](epics/AFTC-E001-agent-discovery.md) |
| AFTC-E002 | AI-Driven Test Generation | P0 - Critical | `DONE` | 10/10 | [Detail](epics/AFTC-E002-test-generation.md) |
| AFTC-E003 | Test Execution Engine | P0 - Critical | `DONE` | 14/14 | [Detail](epics/AFTC-E003-test-execution.md) |
| AFTC-E004 | LLM Evaluation & Multi-Model Analysis | P1 - High | `DONE` | 16/16 | [Detail](epics/AFTC-E004-llm-evaluation.md) |
| AFTC-E005 | Root Cause Analysis & Findings | P1 - High | `DONE` | 12/12 | [Detail](epics/AFTC-E005-root-cause-analysis.md) |
| AFTC-E006 | Script Recommendations & Deployment | P0 - Critical | `DONE` | 22/22 | [Detail](epics/AFTC-E006-script-recommendations.md) |
| AFTC-E007 | Autopilot Autonomous Fix Loop | P1 - High | `DONE` | 12/12 | [Detail](epics/AFTC-E007-autopilot.md) |
| AFTC-E008 | Security & Compliance | P1 - High | `DONE` | 14/14 | [Detail](epics/AFTC-E008-security-compliance.md) |
| AFTC-E009 | Visual Testing | P2 - Medium | `DONE` | 14/14 | [Detail](epics/AFTC-E009-visual-testing.md) |
| AFTC-E010 | Cost Tracking & Optimization | P2 - Medium | `DONE` | 6/6 | [Detail](epics/AFTC-E010-cost-tracking.md) |
| AFTC-E011 | UI & Dashboard Framework | P0 - Critical | `IN PROGRESS` | 26/28 | [Detail](epics/AFTC-E011-ui-framework.md) |
| AFTC-E012 | Platform Foundation & Data Model | P0 - Critical | `DONE` | 28/28 | [Detail](epics/AFTC-E012-platform-foundation.md) |
| AFTC-E013 | Quality Assurance & Test Coverage | P1 - High | `IN PROGRESS` | 18/34 | [Detail](epics/AFTC-E013-quality-assurance.md) |
| AFTC-E014 | Documentation & DevOps | P2 - Medium | `IN PROGRESS` | 5/16 | [Detail](epics/AFTC-E014-documentation-devops.md) |

---

## Release Plan

### v1.0 — Core Testing Platform (Current)

> **Status:** `IN PROGRESS` | **Target:** Q1 2026

| Epic | Scope | Status |
|------|-------|--------|
| AFTC-E001 | Agent sync, parse, metadata extraction | `DONE` |
| AFTC-E002 | 12-category AI test generation | `DONE` |
| AFTC-E003 | AI Evaluation API integration, batch execution | `DONE` |
| AFTC-E012 | Full data model, permissions, named credentials | `DONE` |
| AFTC-E011 | Dashboard, all LWC components | `IN PROGRESS` |
| AFTC-E013 | Apex test coverage >= 75% (15/50 classes covered) | `IN PROGRESS` |
| AFTC-E014 | README, deployment guide, CI/CD | `IN PROGRESS` |

### v1.1 — Advanced Analysis

> **Status:** `DONE`

| Epic | Scope | Status |
|------|-------|--------|
| AFTC-E004 | Multi-LLM judge, consensus scoring | `DONE` |
| AFTC-E005 | Failure clustering, root cause analysis | `DONE` |
| AFTC-E008 | PII detection, field categorization, permission audit | `DONE` |

### v1.2 — Autonomous Operations

> **Status:** `DONE`

| Epic | Scope | Status |
|------|-------|--------|
| AFTC-E006 | Script recommendations, Metadata API deploy | `DONE` |
| AFTC-E007 | Autopilot autonomous fix loop | `DONE` |
| AFTC-E009 | Visual testing via Heroku Playwright service | `DONE` |
| AFTC-E010 | Token cost tracking and optimization | `DONE` |

---

## Dependency Map

```
AFTC-E012 (Platform Foundation)
  └──> AFTC-E001 (Agent Discovery)
         └──> AFTC-E002 (Test Generation)
                └──> AFTC-E003 (Test Execution)
                       ├──> AFTC-E004 (LLM Evaluation)
                       ├──> AFTC-E009 (Visual Testing)
                       └──> AFTC-E005 (Root Cause Analysis)
                              └──> AFTC-E006 (Recommendations & Deploy)
                                     └──> AFTC-E007 (Autopilot)
  └──> AFTC-E008 (Security & Compliance)    [independent]
  └──> AFTC-E010 (Cost Tracking)            [independent]
  └──> AFTC-E011 (UI Framework)             [spans all]
  └──> AFTC-E013 (Quality Assurance)        [spans all]
  └──> AFTC-E014 (Documentation)            [spans all]
```

---

## Key Contacts

| Role | Responsibility |
|------|----------------|
| Product Owner | Feature prioritization, acceptance criteria |
| Tech Lead | Architecture decisions, code review |
| Salesforce Developer | Apex, LWC, metadata implementation |
| QA Engineer | Apex test classes, LWC Jest tests |
| DevOps Engineer | CI/CD pipeline, deployment automation |

---

## Conventions

- **Branch naming:** `feature/AFTC-EXXX-short-description`
- **Commit format:** `AFTC-EXXX: Brief description of change`
- **Apex naming:** `AFTC_` prefix for all custom objects; service class pattern: `*Service`, `*Batch`, `*Queueable`, `*Scheduled`
- **LWC naming:** `aftc` prefix for all components (e.g., `aftcDashboard`)
- **Test classes:** Mirror production class name + `Test` suffix (e.g., `AftcControllerTest`)
