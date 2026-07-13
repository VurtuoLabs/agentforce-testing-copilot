# AFTC-E011: UI & Dashboard Framework

> **Type:** Epic
> **Priority:** P0 - Critical
> **Status:** `IN PROGRESS`
> **Progress:** 26/28 tasks complete

---

## Description

Build the Lightning Web Component (LWC) dashboard, shared UI components, reports, and the Lightning App shell. The UI framework provides the primary user experience for all AFTC features.

---

## Features / Stories / Tasks

### AFTC-E011-F001: Dashboard & Navigation

#### AFTC-E011-S001: As a tester, I want a central dashboard to access all AFTC features

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E011-T001 | Build Dashboard LWC component | Task | — | `DONE` | `lwc/aftcDashboard` |
| AFTC-E011-T002 | Create AFTC Lightning App | Task | — | `DONE` | `applications/AFTC.app` |
| AFTC-E011-T003 | Create Dashboard flexipage | Task | — | `DONE` | `flexipages/AFTC_Dashboard.flexipage` |
| AFTC-E011-T004 | Create custom tabs for key objects | Task | — | `DONE` | `tabs/*.tab` (9 tabs) |

### AFTC-E011-F002: Shared UI Components

#### AFTC-E011-S002: As a developer, I want reusable UI primitives for consistent design across features

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E011-T005 | Build Stat Card component | Task | — | `DONE` | `lwc/aftcStatCard` |
| AFTC-E011-T006 | Build Status Badge component | Task | — | `DONE` | `lwc/aftcStatusBadge` |
| AFTC-E011-T007 | Build Progress Ring component | Task | — | `DONE` | `lwc/aftcProgressRing` |
| AFTC-E011-T008 | Build Code Block component (syntax highlighting) | Task | — | `DONE` | `lwc/aftcCodeBlock` |
| AFTC-E011-T009 | Build Markdown Display component | Task | — | `DONE` | `lwc/aftcMarkdownDisplay` |
| AFTC-E011-T010 | Build Call Tree Node component | Task | — | `DONE` | `lwc/aftcCallTreeNode` |
| AFTC-E011-T011 | Build Chart Canvas component (Chart.js wrapper) | Task | — | `DONE` | `lwc/aftcChartCanvas` |
| AFTC-E011-T012 | Create shared utility module | Task | — | `DONE` | `lwc/utils` |

### AFTC-E011-F003: Reporting & Analytics

#### AFTC-E011-S003: As a manager, I want reports on test coverage, pass rates, and trends over time

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E011-T013 | Build Reports LWC component | Task | — | `DONE` | `lwc/aftcReports` |
| AFTC-E011-T014 | Wire report data queries to AftcController | Task | — | `DONE` | `AftcController.cls` |

### AFTC-E011-F004: Record Pages & Layouts

#### AFTC-E011-S004: As a user, I want well-structured record pages for all AFTC objects

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E011-T015 | Create record flexipages for all objects | Task | — | `DONE` | `flexipages/*.flexipage` (17) |
| AFTC-E011-T016 | Create page layouts for all objects | Task | — | `DONE` | `layouts/*.layout` (18) |

### AFTC-E011-F005: Static Resources

#### AFTC-E011-S005: As a developer, I need static resources for styles and libraries

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E011-T017 | Create aftcStyles.css static resource | Task | — | `DONE` | `staticresources/aftcStyles.resource` |
| AFTC-E011-T018 | Include Chart.js library as static resource | Task | — | `DONE` | `staticresources/chartJs.resource` |

### AFTC-E011-F006: Accessibility & Polish

#### AFTC-E011-S006: As a user, I want the UI to meet WCAG 2.1 AA accessibility standards

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E011-T019 | Audit all LWC components for ARIA labels | Task | — | `TO DO` | — |
| AFTC-E011-T020 | Add keyboard navigation support | Task | — | `TO DO` | — |

### AFTC-E011-F007: Controller Layer

#### AFTC-E011-S007: As a developer, I need a central Apex controller exposing all LWC methods

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E011-T021 | Build AftcController with 40+ @AuraEnabled methods | Task | — | `DONE` | `AftcController.cls` |
| AFTC-E011-T022 | Support model selection across all operations | Task | — | `DONE` | `AftcController.cls` |
| AFTC-E011-T023 | Build model options LWC utility | Task | — | `DONE` | `lwc/modelOptions` |

### AFTC-E011-F008: Feature-Specific Components

#### AFTC-E011-S008: As a developer, each epic has its own dedicated LWC components

| ID | Task | Type | Assignee | Status | Artifact |
|----|------|------|----------|--------|----------|
| AFTC-E011-T024 | Agent Explorer (AFTC-E001) | Task | — | `DONE` | `lwc/aftcAgentExplorer` |
| AFTC-E011-T025 | Test Generator (AFTC-E002) | Task | — | `DONE` | `lwc/aftcTestGenerator` |
| AFTC-E011-T026 | Test Runner (AFTC-E003) | Task | — | `DONE` | `lwc/aftcTestRunner` |
| AFTC-E011-T027 | Script Recommender (AFTC-E006) | Task | — | `DONE` | `lwc/aftcScriptRecommender` |
| AFTC-E011-T028 | Test Team (AFTC-E007) | Task | — | `DONE` | `lwc/aftcTestTeam` |

---

## Acceptance Criteria

- [x] Dashboard provides navigation to all AFTC features
- [x] 25 functional LWC components + 2 utility modules built
- [x] Shared components (StatCard, StatusBadge, ProgressRing, etc.) reused across features
- [x] All objects have dedicated record pages and layouts
- [x] Chart.js integrated for data visualization
- [ ] WCAG 2.1 AA accessibility audit complete
- [ ] Keyboard navigation tested across all components

---

## Dependencies

| Direction | Epic | Reason |
|-----------|------|--------|
| Depends on | AFTC-E012 | All LWC components read/write AFTC custom objects |
| Spans | All Epics | UI components built for every feature epic |
