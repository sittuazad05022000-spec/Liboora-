# Liboora ↔ Autonomy Integration Design (Phase 9 design; implemented as the Phase 10 pilot)

Status: **APPROVED FOR PILOT** — decisions D1–D8 + D8a approved by the Product Owner
on 2026-12-02; see `docs/phase9_decision_record.md` (approval block). **As built
(Phase 10 closure review, 2026-12-03):** the pilot was authorized, implemented,
audited and remediated (findings F1–F10); all quality gates are green — package
171/171, app 973/973, `dart analyze` clean both, boundary checker PASS. Autonomy
remains a standalone Dart package at `autonomy/` (never moved into `lib/`). Frozen
API surface: see `docs/api_contract.md`. §9 below is the approved design record:
as-built filenames differ (`lib/app/shared/autonomy_pilot_page.dart` for the
proposed `autonomy_settings_page.dart`; controller/page/dialog split per the
closure report) and §11 items 5/6 carry as-built status notes at the end of §11.
One open governance item remains: the **D2/D8a composition interpretation is
PENDING PO APPROVAL** — see §10 and the Phase 10 closure record of the decision
record. No decision was changed by Phase 10.

---

## 1. Scope and non-goals

**Scope of this document**: API contract freeze, operation/permission mapping,
approval workflows, lifecycle/persistence/error-handling ownership, audit
association, security boundaries, and a minimal read-only integration pilot design.

**Non-goals**: implementing integration; adding autonomy features; introducing
agent/AI capabilities that Liboora does not have; changing the autonomy schema.

## 2. Ground truth (verified)

### 2.1 Liboora app (audited, read-only survey)

- Multi-tenant Smart Library OS (India): enrollment, membership, QR attendance,
  seating, fees. OTP-only auth. Roles: Owner / Manager / Reception (staff),
  Student / Parent (student). **No network calls.**
- **No agent, task-planner, git, PR, deployment, or settings modules exist.**
- Composition root: `AppContainer` (`lib/bootstrap/di.dart`) — only file allowed to
  know ports and adapters; constructed once in `main()` and injected down. Ports in
  `packages/liboora_contracts` (rank 0); adapters in `lib/platform/**`.
- State: `provider` + `ChangeNotifier` (`SessionController`); `Navigator 1.0`;
  errors surface as color-coded `SnackBar` (`DomainError` translated at boundaries
  per `DEVELOPER_GUIDE.md` §7); `ConsoleTelemetry` (200-entry ring buffer) and
  `AuditTrail` via `EventBus` (`lib/platform/audit/audit.dart`).
- Persistence: **Hive** (box `liboora_v1`) behind rank-0 `DurableKeyValueStore`
  (`lib/platform/data/data.dart`); composite keys `'<namespace>::<key>'`;
  `shared_preferences` is declared in the app pubspec but **unused by app code**.
- Fail-closed authorization precedent: `PolicyDecisionPoint`
  (`lib/domain/library/policy/policy.dart`) — authority enforced inside use cases,
  never in UI. Job execution analogue: `InProcessJobRuntime`
  (`lib/platform/services/services.dart`); queued-flush analogue:
  `OfflineSyncEngine`.
- No settings screen; app-level preferences live in `AccountSheet`
  (`lib/app/shared/account_sheet.dart`). Architecture test
  (`test/architecture/app_boundary_test.dart`) forbids role branching in shared chrome.

### 2.2 Autonomy package (audited, Phase 8, 165 tests green)

Fail-closed control plane: `AutonomyStore` (serialized write queue, quarantine,
use-after-close guards) + `ApprovalEngine` (floors → hard approval → manual gate →
grant+policy) + `BudgetTracker` (exact-at-limit enforcement, fail-closed degenerate
budgets) + `AutonomyRunController` (per-run lifecycle, audited decisions,
issued-request-only approval resolution) + flat schema v1 codec.

## 3. Integration architecture & dependency map

Direction of dependencies is strictly downward; autonomy never imports app code.

```
rank 9  lib/app/**                 (screens, shells — provider/Navigator 1.0)
          │  watches
rank 8.5 AutonomyController        (NEW app-side ChangeNotifier, lib/app/shared/)
          │  calls
rank 8  lib/bootstrap/di.dart      (AppContainer — composition root, sole wiring point)
          │  constructs & owns
          ▼
┌────────────────────────────────────────────────────────────────┐
│  autonomy package (path dependency, standalone)                │
│                                                                │
│  AutonomyStore ── owns ──> Persistence port                    │
│      │                          └── SharedPreferencesPersistence │
│      │                              (D1 approved: Option A;       │
│      │                               Hive adapter rejected for    │
│      │                               the initial pilot)           │
│      ├── settings snapshots ──> AutonomyRunController          │
│      │                            ├── ApprovalEngine           │
│      │                            │     └── SecurityFloors     │
│      │                            └── BudgetTracker            │
│      └── auditLog ──> AuditLog ── (onEntry) ── [D5 approved] AuditTrail │
└────────────────────────────────────────────────────────────────┘
          ▼
rank 0  packages/liboora_contracts  (only if D1/D5 adapters chosen)
```

Rules:
- Only `di.dart` constructs `AutonomyStore`; only the pilot surface consumes
  `AutonomyRunController`.
- The app depends on `package:autonomy/autonomy.dart` exclusively; no `lib/src/` imports.
- `pubspec.yaml` gains `autonomy: {path: autonomy}` — pilot scope, needs authorization.
- Autonomy depends only on Flutter SDK + `shared_preferences`; dependency direction is
  app → autonomy, never reverse.

## 4. Liboora-to-Autonomy operation & permission mapping

Liboora currently has **no agent features**. The mapping below is therefore honest
about what exists. Nothing is mapped speculatively: `ACTIVE` = pilot (read-only),
`CANDIDATE` = structural analogue exists, needs PO decision, `RESERVED` = no app
analogue today; enforcement still active via floors/hard approval.

| AutonomyOperation | Liboora surface (evidence) | Mapping status |
|---|---|---|
| `taskPlanning` | pilot: plan-only run narration (no domain mutation) | **ACTIVE** (pilot; in `ModeTemplates.assist` → `Allowed` in started runs) |
| `architectureReview` | pilot: review-only run narration (no domain mutation) | **ACTIVE surface mapping, approval-gated** — D8a-1 approved: `ModeTemplates.assist` used exactly as defined (`architectureReview ∉` assist) ⇒ `RequiresApproval`, resolved per use via the §5 dialog |
| `taskExecution` | `InProcessJobRuntime.submit` (`lib/platform/services/services.dart` L100+) | CANDIDATE [D2] |
| `autoContinue` | `OfflineSyncEngine` auto-flush of `QueuedMutation`s | CANDIDATE [D2] |
| `documentationUpdates` | none (no docs generation feature) | RESERVED [D2] |
| `codeModification`, `bugFixing`, `testExecution` | none | RESERVED [D2] |
| `gitCommit`, `prCreation`, `gitPush`, `prMerging` | none | RESERVED [D2] |
| `productionDeployment`, `externalActions` | none (no network layer) | RESERVED [D2] |
| `forcePush`, `secretAccess`, `auditDisabling`, `approvalBypass` | n/a | **Floors — blocked unconditionally, never mapped** |

Permission preset mapping (mode → what the app would expose):
- `manual` → autonomy surface visible, runs only on explicit start (engine gate).
- `assist` → **D8a-1 approved**: `ModeTemplates.assist` exactly as defined —
  `taskPlanning` is `Allowed` in started runs; `architectureReview` (not in the
  assist template) is approval-gated (`RequiresApproval`, resolved per use);
  everything else requires approval or is blocked (fail-closed).
- `semiAutonomous` / `fullyAutonomous` / `unrestricted` → **hidden in the UI for the
  pilot** (D3 approved); templates remain frozen in the package.

## 5. Human approval & denial workflow

Resolution contract (already enforced by the package): only requests issued by
`authorize()` during the current run; unknown/stale → `StateError`; every resolution
audited. App-side workflow (design):

```
RunController.authorize(op)
        │ RequiresApproval(request)
        ▼
AutonomyController exposes pendingRequest (ChangeNotifier)
        ▼
Approval dialog (reuse showDialog<bool> pattern from reception_desk.dart L302)
  shows: operation displayName, reason, requestedAt, run context, budget state
        │ user chooses
        ├── Confirm  ─▶ controller.resolveApproval(request, true)  ─▶ granted
        └── Cancel   ─▶ controller.resolveApproval(request, false) ─▶ denied
        ▼
granted   ─▶ app performs the operation, records run record
denied    ─▶ app must not perform the operation; snackbar confirmation
```

Rules:
- Denial is final for that request; the app re-requests only by calling `authorize`
  again (which re-audits).
- While a request is pending, the run pauses (app-side wait; the controller has no
  timers — package is fully synchronous).
- **[PO-DECISION D4 — APPROVED]**: write-approval UX is deferred; read-only pilot
  only. The §5 Confirm/Cancel dialog ships solely for approval-gated
  `architectureReview` requests. Request expiry/timeout, approver roles beyond D6,
  batch approvals, and denial side-effects are out of pilot scope and require a new
  PO decision.

## 6. App lifecycle, persistence ownership, error handling

**Ownership**
- `AppContainer` owns exactly one `AutonomyStore` (constructed in `di.dart`,
  injected like every other service). The app never constructs a second store.
- The store owns its persistence adapter. Two options:
- **Option A (current, D1 APPROVED)**: `SharedPreferencesPersistence` (package-owned key
    `autonomy_settings_v1`). Zero new app code; key lives outside Hive.
  - **Option B [rejected for the initial pilot]**: new `HiveAutonomyPersistence` adapter in
    `lib/platform/data/` implementing the package's `Persistence` port on top of
    `DurableKeyValueStore` with namespace `'autonomy'` (key `autonomy::settings_v1`),
    matching the app's storage convention. Adapter is ~30 lines, app-side only;
    package stays standalone. Requires a new PO decision plus an A→B migration.

**Lifecycle**
- `main()`: after the Hive box opens and before `LiboraaApp`, `store.initialize()`.
  Boot-failure path follows the existing `BootScreen(error:)` convention.
- Run lifecycle: one `AutonomyRunController` per run, created from
  `store.settings`, `try/finally end()`. No app-lifecycle hooks needed: the package
  is synchronous; settings snapshots make pause/resume safe by construction.
- `store.close()` is only for tests/teardown; the app does not close the store at
  runtime.

**Error handling (translate at boundary, per DEVELOPER_GUIDE §7)**
- `StateError` from the package = programming bug → allowed to surface in debug
  (assert), never shown as a business outcome.
- Corrupt persisted settings → already handled inside the store (quarantine +
  defaults + audit); the app only observes via `auditLog`.
- Persistence write failure (rethrown by `saveSettings`) → caught at the call site →
  danger `SnackBar` + `telemetry.log(...)`, mirroring `reception_desk.dart` patterns.

## 7. Audit ↔ Liboora operation association

Current package audit surface: `AuditLog` (in-memory, 500 cap, `onEntry` callback,
typed entries with metadata) + `runRecords` (raw strings, 500 cap).

Gap: no correlation ID tying an audit entry to a concrete Liboora operation/job.
Proposed association design (package extension — **D5 APPROVED: Option B**, subject
to verified AuditTrail API compatibility; no audit persistence expansion):
1. **Correlation convention (no code change needed for the pilot)**: app passes
   human-readable details via existing fields — `runRecords` entries
   `'<runId>:<op>:<decision>'` and `AuditLog` messages already carry operation names.
2. **Contract extension (Phase 10 candidate, D5 APPROVED)**: optional `correlationId` /
   `runId` in `AuditEntry.metadata` and a `runId` on `AutonomyRunController`,
   plumbed into every `record*` call. Purely additive; schema unaffected.
3. **Bridge**: app-side subscription `store.auditLog.onEntry` → `AuditTrail`
   (EventBus) with `liboora.autonomy.*` fact names, so autonomy decisions appear in
   the existing immutable audit trail. **D5 APPROVED with constraint**: bridge
   subject to verified AuditTrail fact-API compatibility before implementation;
   no audit persistence expansion (audit stays memory-only).

## 8. Security boundaries

Must **never** bypass authorization (enforced in-package, non-configurable):
- **Security floors** — `forcePush`, `secretAccess`, `auditDisabling`,
  `approvalBypass`: always `Blocked`, stripped from serialized settings, immune to
  any mode/permission/policy state.
- **Hard-approval ops** — `gitPush`, `prMerging`, `productionDeployment`,
  `externalActions`: always human-approved regardless of mode. Reserved in Liboora
  but the guard stays armed.
- **Trust boundary rules** (app side):
  1. All decisions flow through `ApprovalEngine` via a running controller; the app
     must never construct `Allowed(...)` itself or interpret ops outside the engine.
  2. Settings mutate only via `store.updateSettings`; decoded collections are
     unmodifiable (Phase 8 fix); no direct persistence writes.
  3. Approvals resolve only for requests issued in the current run (Phase 8 fix) —
     fabricated/stale approvals throw and are never audited as granted.
  4. `AutonomyRunController` requires an explicit `start()`; manual mode blocks
     `taskExecution` outside started runs.
  5. Budgets are enforced with exact-at-limit semantics; degenerate values fail
     closed; codec clamps untrusted ranges (1..1000 / 1..1000 / 0..10 / 1..1440).
  6. Corrupt storage is quarantined + defaulted, never crash-decoded, never
     partially applied.
  7. The package performs no I/O beyond the injected `Persistence`; no network.

**[PO-DECISION D6 — APPROVED]** autonomy availability is **Owner-only for the
initial pilot**; no student, parent or manager access. Package has no role concept —
roles are enforced app-side at the surface entry point, consistent with the
`PolicyDecisionPoint` precedent (authority enforced away from UI internals); the
pilot surface must never be reachable from student/parent boundaries. Per-tenant
enablement is not approved for the pilot.

## 9. Minimal first-integration pilot (read-only) — design

**Pilot principle**: no Liboora domain state can be mutated by the pilot. Only
`taskPlanning` and `architectureReview` are `ACTIVE`; all other ops remain
fail-closed (requires approval / blocked). Runs produce narration text only.

Proposed changes (all require authorization before implementation):
| File | Change |
|---|---|
| `pubspec.yaml` | add `autonomy: {path: autonomy}` |
| `lib/bootstrap/di.dart` | construct `AutonomyStore` (D1 approved: Option A — `SharedPreferencesPersistence`), `initialize()` in `main()`, expose via container |
| `lib/app/shared/autonomy_controller.dart` (new) | `ChangeNotifier`: exposes `settings`, `isRunning`, `pendingApproval`, `runRecords`; wraps controller lifecycle `try/finally end()` |
| `lib/app/shared/autonomy_settings_page.dart` (new, role-neutral) | mode display, budget display, run log (`store.runRecords`), run start/end — reachable from `AccountSheet` only for the Owner role (D3 placement + D6 Owner-only approved; avoids the role-branching ban) |
| `lib/app/shared/autonomy_approval_dialog.dart` (new) | approval UX per §5 |
| `test/` (app) | wiring + widget tests per §10 |

**Acceptance criteria**
1. `taskPlanning` authorizes as `Allowed` in `assist` mode inside a started run
   (D8a-1: `ModeTemplates.assist` exactly as defined); `architectureReview` is
   approval-gated — `RequiresApproval`, resolved per use via the §5 dialog; every
   other op returns `RequiresApproval`/`Blocked`.
2. A pilot run cannot mutate any Hive box (test asserts store contents unchanged).
3. Approval denial path leaves zero `approvalGranted` audit entries for that request.
4. Kill-and-restart: settings survive via the chosen persistence and quarantine a
   corrupted payload (package tests already prove both).
5. All existing app tests + autonomy suite (165 tests) remain green.

## 10. Decisions — RESOLVED (approved by the Product Owner, 2026-12-02)

All decisions D1–D8 + D8a are **APPROVED**; the authoritative record with options,
consequences, and the approval block is `docs/phase9_decision_record.md`. Summary:

| # | Approved decision |
|---|---|
| D1 | Option A — `SharedPreferencesPersistence` initially |
| D2 | Pilot operations only (`taskPlanning`, `architectureReview` mapped); all others RESERVED and fail-closed |
| D3 | Read-only pilot; AccountSheet placement; higher autonomy modes hidden |
| D4 | Defer write-approval UX; read-only pilot only |
| D5 | Option B — `runId`/`correlationId` metadata + AuditTrail bridge, subject to verified API compatibility; no audit persistence expansion |
| D6 | Owner-only access for the initial pilot; no student, parent or manager access |
| D7 | Package budget defaults 10/12/2/60 |
| D8 | Assist mode |
| D8a | Option 1 — `ModeTemplates.assist` exactly as defined; `architectureReview` stays approval-gated (no custom preset) |

Any change to these decisions (e.g. expanding the operation set, Hive persistence,
write-approval UX, broader roles) requires a **new** PO decision.

**PENDING PO APPROVAL — D2/D8a composition interpretation (recorded 2026-12-03,
Phase 10 closure review; neither approved decision is amended).** D2 says all 16
non-pilot operations "remain RESERVED and fail-closed"; D8a-1 keeps
`ModeTemplates.assist` exactly as defined, under which the **engine** authorizes 5
non-pilot operations (`taskExecution`, `codeModification`, `bugFixing`,
`testExecution`, `documentationUpdates`) as `Allowed` inside a started run. Two
readings exist:
- **(i) engine-level fail-closed** — the engine itself must return
  `RequiresApproval`/`Blocked` for all 16. Unsatisfiable together with D8a-1
  (template-as-is grants 5 of them) without amending D8a or the frozen engine.
- **(ii) surface-level fail-closed** — the pilot must refuse to offer or execute
  them, whatever the engine says.

**Implemented posture: (ii).** `AutonomyPilotController.request` throws
`StateError` for every operation outside `{taskPlanning, architectureReview}`
(`lib/app/shared/autonomy_controller.dart`), no app code can construct a run
elsewhere (source-scan test), the engine contract is untouched (engine-level
matrix tests in `assist` and `manual`), and the D2-over-D8a composition is locked
by test. The PO is asked to confirm reading (ii) for the record, or amend a
decision if reading (i) was intended. See the Phase 10 closure record of
`docs/phase9_decision_record.md`.

## 11. Test plan

**Package (exists, green)**: 165 tests across 8 files covering codec
strictness/clamping/v0 migration, fail-closed engine, floors, budget boundaries,
queue FIFO serialization, use-after-close, quarantine, restart round-trips
(InMemory + SharedPreferences), forged-approval rejection, audit integrity.

**App-side pilot tests (to implement with the pilot, after authorization)**:
1. *Wiring*: container exposes one initialized store; `settings` loads defaults on
   first boot; re-boot adopts persisted settings.
2. *Pilot authorization matrix*: for both pilot ops and all 16 others, assert the
   controller decision matches §9 acceptance criterion 1 in `assist` and `manual`.
3. *No-mutation invariant*: hash all Hive boxes before/after a full pilot run —
   unchanged.
4. *Approval UX*: dialog renders request fields; Confirm → `granted` + audit;
   Cancel → `denied` + audit; forged request → `StateError`, no `approvalGranted`
   entry.
5. *Persistence failure*: adapter throwing → danger SnackBar + telemetry, in-memory
   settings unchanged (mirrors package contract).
6. *Quarantine UX*: pre-seed corrupted storage → app boots with defaults and shows
   quarantine evidence in the run log surface.
7. *Boundary safety*: autonomy imports appear only in `di.dart` +
   `lib/app/shared/autonomy_*`; no `package:autonomy/src/` imports (lint/arch test).

**As-built status (Phase 10 closure, 2026-12-03):** items 1–4 and 7 are implemented
and tested in `test/autonomy_pilot_test.dart` (17 tests). Item 5 is **N/A by
design**: the read-only pilot has no settings-save call site, so no
persistence-failure SnackBar path exists; the only write path is boot, which is
non-fatal and logs telemetry (`autonomy-pilot-unavailable`) with a test proving
the app stays healthy. Item 6 is **partially covered**: quarantine + defaults are
proven by package tests, and the corrupted-payload path surfaces as
`liboora.autonomy.corruptionQuarantine` facts in the mirrored audit trail; the
"run log surface" wording overreaches the approved §9 page design (mode, budget,
run log, run start/end), so no quarantine display was built — displaying it in the
run log would be new scope requiring authorization. Package suite is now **171**
tests (165 + 6 D5 trace tests); app suite **973** (§9 criterion 5's "165" was the
accurate Phase 9 figure).

Gate for every change: `dart format --set-exit-if-changed`, `dart analyze`,
`flutter test` in `autonomy/`; `flutter test` in app root.
