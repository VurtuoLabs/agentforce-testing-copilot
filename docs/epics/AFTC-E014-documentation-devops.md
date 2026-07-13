# AFTC-E014: Documentation & DevOps

> **Type:** Epic
> **Priority:** P2 - Medium
> **Status:** `IN PROGRESS`
> **Progress:** 5/16 tasks complete

---

## Description

Provide comprehensive project documentation (README, architecture guides, deployment guides), establish CI/CD pipelines for automated testing and deployment, and maintain living documentation of known issues and decisions.

---

## Features / Stories / Tasks

### AFTC-E014-F001: Project Documentation

#### AFTC-E014-S001: As a developer, I want a comprehensive README so new contributors can onboard quickly

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E014-T001 | Write project README with overview, setup, architecture | Task | — | `TO DO` | — |
| AFTC-E014-T002 | Document environment setup prerequisites | Task | — | `TO DO` | — |
| AFTC-E014-T003 | Document Named Credential setup (API keys) | Task | — | `TO DO` | — |
| AFTC-E014-T004 | Document permission set assignment guide | Task | — | `TO DO` | — |

#### AFTC-E014-S002: As a developer, I want architecture documentation so I understand the system design

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E014-T005 | Create architecture overview diagram | Task | — | `TO DO` | — |
| AFTC-E014-T006 | Document data model ERD | Task | — | `TO DO` | — |
| AFTC-E014-T007 | Document LLM integration patterns | Task | — | `TO DO` | — |

### AFTC-E014-F002: Operational Documentation

#### AFTC-E014-S003: As an operator, I want troubleshooting guides for common issues

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E014-T008 | Document agent deployment issues (23 issues) | Task | — | `DONE` | `docs/agent deployment issues.md` |
| AFTC-E014-T009 | Document visual test service setup & troubleshooting | Task | — | `DONE` | `visual-test-service/README.md`, `TROUBLESHOOTING.md` |
| AFTC-E014-T010 | Document testing agent team setup | Task | — | `DONE` | `testing-agent-team/README.md` |
| AFTC-E014-T011 | Document automated process user setup | Task | — | `TO DO` | — |

### AFTC-E014-F003: JIRA-Style Project Tracking

#### AFTC-E014-S004: As a project manager, I want structured project tracking documentation

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E014-T012 | Create project tracker with epic index | Task | — | `DONE` | `docs/PROJECT_TRACKER.md` |
| AFTC-E014-T013 | Create detailed epic breakdown documents | Task | — | `DONE` | `docs/epics/AFTC-E001..E014*.md` |

### AFTC-E014-F004: CI/CD Pipeline

#### AFTC-E014-S005: As a DevOps engineer, I want automated pipelines for testing and deployment

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E014-T014 | Create GitHub Actions workflow for Apex test runs | Task | — | `TO DO` | — |
| AFTC-E014-T015 | Create GitHub Actions workflow for LWC Jest tests | Task | — | `TO DO` | — |
| AFTC-E014-T016 | Create deployment pipeline (scratch org, sandbox, prod) | Task | — | `TO DO` | — |

---

## Acceptance Criteria

- [ ] README covers: overview, prerequisites, setup, architecture, contributing
- [x] Deployment issues documented (23 known issues)
- [x] External service documentation complete (visual test, testing agent team)
- [x] JIRA-style project tracker created with full epic breakdown
- [ ] CI/CD pipeline runs Apex tests on every PR
- [ ] CI/CD pipeline runs LWC Jest tests on every PR
- [ ] Deployment pipeline supports scratch org, sandbox, and production targets

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E013 | CI/CD pipelines execute test suites from QA epic |
| Spans | All Epics | Documentation covers all features |
