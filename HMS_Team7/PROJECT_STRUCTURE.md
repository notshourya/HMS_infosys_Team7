# HMS Team 7 - Project Structure Baseline

This file defines the codebase structure used for Sprint 1 delivery.

## Goals
- Keep role-based features isolated (`Patient`, `Doctor`, `Admin`, `Lab`, `Staff`).
- Separate reusable UI and business services from feature screens.
- Avoid large "god files" by keeping one primary screen per file.
- Make backlog stories traceable to concrete modules/files.

## Top-Level Layout
- `HMS_Team7/HMS_Team7App.swift`: app bootstrap and dependency injection.
- `HMS_Team7/Config`: runtime config and secrets templates.
- `HMS_Team7/Core`: shared models, services, extensions, and utilities.
- `HMS_Team7/Features`: role/business feature modules.
- `HMS_Team7/Intents`: Siri/App Intents integration.
- `HMS_Team7/Docs`: execution docs, sprint maps, and engineering notes.

## Core Layer Rules
- `Core/Models`: app-wide domain and persistence models.
- `Core/Services`: cross-feature business services (auth, reminder, consent, payment, etc.).
- `Core/Utilities`, `Core/Extensions`: technical helpers only.
- No feature-specific UI logic in `Core`.

## Feature Layer Rules
Each feature should follow this pattern as it evolves:
- `Features/<Role>/<Feature>/...View.swift`: screen-level views.
- `Features/<Role>/<Feature>/Components/...`: feature-scoped reusable UI.
- `Features/<Role>/<Feature>/...Sheet.swift`: modal flows.

Current Sprint 1 priority is to enforce separation by role and by feature boundary before adding new behavior.

## Naming Conventions
- File name matches primary type name.
- Suffixes:
  - `...View.swift` for screens
  - `...Sheet.swift` for modal flows
  - `...Service.swift` for services
  - `...Models.swift` for grouped model definitions
- Keep enums and helper types close to their owning feature unless reused globally.

## Sprint 1 Scope Alignment
See `Docs/Sprint1/BacklogToModuleMap.md` for direct mapping from SCRUM tickets to modules.

## Incremental Refactor Policy
- Prefer small safe refactors over large file moves.
- Move/split code without changing behavior first.
- After each structural split, keep existing UI wiring intact.
- Backend integration changes are tracked separately from structural changes.
