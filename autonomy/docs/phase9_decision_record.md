# Phase 9 — Product Owner Decision Record (Autonomy Integration, D1–D8)

**Record status: ALL DECISIONS PROPOSED — NONE APPROVED.**
Sources (authoritative): `autonomy/docs/api_contract.md` (frozen v1.0.0 contract),
`autonomy/docs/integration_design.md` (Phase 9 design).
This record amends one factual point in `integration_design.md` §4/§9 (docs only,
no code change): `architectureReview` is **not** part of `ModeTemplates.assist`
(assist = 6 ops; `architectureReview` ∈ semiAutonomous) — captured as sub-decision
**D8a** below.

Decisions are **proposals for discussion**, not approvals. No application or package
implementation has been modified. Nothing committed.

Decision dependencies: D2 ↔ D8a (active op set vs pilot preset) · D3 ↔ D6 (surface
placement vs role gating) · D4 ↔ D6 (approver roles) · D1 ↔ D5 (audit persistence) ·
D8a-3 amends D2.

---

## D1 — Persistence backing

**Options**
- **A**: `SharedPreferencesPersistence` (package-owned key `autonomy_settings_v1`).
- **B**: app-side `HiveAutonomyPersistence` on `DurableKeyValueStore`, namespace
  `'autonomy'` (key `autonomy::settings_v1`), implementing the package's
  `Persistence` port in `lib/platform/data/`.

**Recommendation (PROPOSED, per given default): A initially.** Zero new app code;
already covered by package tests including restart round-trip through a reopened
store. B remains the target-state recommendation (app convention is Hive;
`shared_preferences` is otherwise unused by app code).

| Consequence | Detail |
|---|---|
| Security | Identical fail-closed/quarantine behavior either way (package-level). A: settings are device-global, not tenant-partitioned — acceptable for device-level config; B would allow per-tenant partitioning if ever required |
| Compatibility | Serialized payload identical (flat schema v1); A→B later needs a one-time migration (read SharedPreferences → write Hive → remove old key); codec unaffected |
| Implementation | A: none. B: ~30-line adapter + `di.dart` wiring + tests |

**Status: UNRESOLVED** (proposal: A initially, B as follow-up; migration timing open).

## D2 — Operation mapping scope

**Options**
- **(a)** [PROPOSED, per given default]: only `taskPlanning` + `architectureReview` ACTIVE.
- **(b)** additionally `taskExecution` → `InProcessJobRuntime.submit`
  (`lib/platform/services/services.dart` L100+).
- **(c)** additionally `autoContinue` → `OfflineSyncEngine` flush.
- **(d)** broader reserved set — not implementable: no app analogues exist
  (docs/code-mods/git/PR/deploy/external).

**Recommendation (PROPOSED): (a).** Only ops with a real read-only pilot surface;
all 16 others remain fail-closed (`RequiresApproval`/`Blocked`); floors and
hard-approval guards stay armed regardless of mapping.

| Consequence | Detail |
|---|---|
| Security | Minimal ACTIVE set = minimal risk; the pilot no-mutation invariant depends on it |
| Compatibility | None — mapping is app-side; `AutonomyOperation` enum is frozen (18 values) |
| Implementation | Pilot authorization-matrix test must assert all 16 non-pilot ops fail closed in assist/manual |

**Status: UNRESOLVED** (whether `taskExecution`/`autoContinue` become product
requirements later is open).

## D3 — Pilot scope & UI placement

**Options**
- **(a)** [PROPOSED per given default]: read-only pilot per `integration_design.md` §9;
  defer UI-expansion decisions.
- **(b)** placement: settings surface inside `AccountSheet` (recommended for pilot —
  avoids the role-branching ban in `test/architecture/app_boundary_test.dart`)
  vs a new role-neutral `AppDestination`.
- **(c)** higher modes (`semiAutonomous`/`fullyAutonomous`/`unrestricted`):
  visible-but-disabled vs hidden.

**Recommendation (PROPOSED): read-only pilot now; AccountSheet placement; higher
modes hidden for pilot; all UI-expansion decisions deferred.**

| Consequence | Detail |
|---|---|
| Security | Role-neutral shared chrome is mandated by the architecture test; no mode switching above assist in the pilot |
| Compatibility | Reuses existing Navigator 1.0 / dialog / snackbar patterns |
| Implementation | §9 file list (pubspec path dep, `di.dart` wiring, `AutonomyController`, settings page, approval dialog) — all pending authorization |

**Status: UNRESOLVED** (placement (b) and mode visibility (c) sub-decisions open).

## D4 — Human approval UX policy

**Options**
- **(a)** [PROPOSED, per given default]: defer write-approval UX.
- **(b)** define now: approver role restriction, request expiry/timeout, batch
  approvals, denial side-effects (e.g. lock further requests in a run).

**Recommendation (PROPOSED): defer for the pilot.** The pilot UI requests only the
two ACTIVE read-only ops (`Allowed` under D8a), so approval flows surface only via
fail-closed paths; the §5 approval dialog (Confirm/Cancel) still ships as the single
approval surface.

| Consequence | Detail |
|---|---|
| Security | Until approver gating exists, anyone reaching the pilot surface can approve requests — mitigated by read-only ops + D6 surface restriction; the package already rejects forged/stale requests (`StateError`) and audits every resolution |
| Compatibility | Expiry/timeouts must be app-side (package is synchronous, no timers) |
| Implementation | Deferred; dialog per §5 only |

**Status: UNRESOLVED** (approver roles, expiry, batching, denial side-effects open).

## D5 — Audit ↔ Liboora operation association

**Options**
- **(a)** status quo: memory-only audit, no correlation IDs.
- **(b)** [PROPOSED, per given default]: additive extension — optional
  `runId`/`correlationId` in `AuditEntry.metadata` + optional `runId` on
  `AutonomyRunController`, plumbed through `record*` calls; app-side bridge
  `store.auditLog.onEntry` → `AuditTrail` (EventBus, `liboora.autonomy.*` facts),
  subject to AuditTrail fact-API compatibility.
- **(c)** (b) + persisted audit log.

**Recommendation (PROPOSED): (b).** Improves traceability; purely additive.

| Consequence | Detail |
|---|---|
| Security | Additive metadata only — does not alter floors, fail-closed behavior, or schema v1 |
| Compatibility | New optional metadata keys; 7 entry types unchanged; bridge depends on the existing `AuditTrail`/`EventBus` contract — compatibility must be verified before implementation |
| Implementation | Package change (Phase 10 candidate) + app-side bridge; nothing implemented now |

**Status: UNRESOLVED** (audit persistence (c) explicitly deferred).

## D6 — Role / tenant availability

**Options**: (a) Owner-only; (b) Owner + Manager; (c) all staff; (d) per-tenant
enablement flag. Proposed default: **restrict pilot to explicitly authorized roles**.

**Recommendation (PROPOSED): restrict to explicitly authorized roles — concrete
candidate Owner + Manager; Reception, Student, Parent excluded; per-tenant
enablement deferred.** The exact role set is the unresolved part.

| Consequence | Detail |
|---|---|
| Security | Package has no role concept — roles are enforced app-side at the surface entry point, consistent with the `PolicyDecisionPoint` precedent; the pilot surface must never be reachable from student/parent boundaries |
| Compatibility | Shared chrome must stay role-neutral (architecture test) → gating via `AccountSheet` entry visibility or boundary-shell destinations |
| Implementation | Role check at surface entry; tests for negative access (student/parent cannot reach) |

**Status: UNRESOLVED** (exact role set; tenant flag).

## D7 — Budget defaults

**Options**: **(a)** [PROPOSED, per given default] package defaults
`maxTasksPerRun 10 / maxStepsPerTask 12 / maxFixAttempts 2 / maxRunMinutes 60`;
**(b)** product-specific values (any within codec clamp ranges
`1..1000 / 1..1000 / 0..10 / 1..1440`).

**Recommendation (PROPOSED): (a) for the pilot** — tested, clamp-verified,
conservative; changing defaults later is a settings-construction change, not a
schema change.

| Consequence | Detail |
|---|---|
| Security | Budgets are the runaway control; codec clamps untrusted persisted values; degenerate programmatic values fail closed (Phase 8 verified) |
| Compatibility | Defaults feed `AutonomySettings.defaults()` and v0 migration outcomes; keep frozen for v1.0.0 |
| Implementation | None under (a) |

**Status: PROPOSED as default** ((b) values open if the PO wants different numbers).

## D8 — Pilot mode preset

**Options**: **(a)** [PROPOSED, per given default] `assist`; (b) `manual`;
(c) higher modes.

**Recommendation (PROPOSED): (a) `assist`** — `taskPlanning` ∈ `ModeTemplates.assist`
and is `Allowed` inside started runs. **However** `architectureReview` ∉
`ModeTemplates.assist` ⇒ fail-closed `RequiresApproval` unless a preset override is
used. **D8a sub-decision (UNRESOLVED)** — choose exactly one:
- **D8a-1**: keep template as-is → `architectureReview` always requires approval in
  the pilot (each use human-approved).
- **D8a-2** (recommended): assist-derived pilot preset —
  `ModeTemplates.createSettingsForMode(assist).copyWith(editableOperations: +architectureReview, operationPolicies: +architectureReview: notRequired)`.
  The frozen contract explicitly permits policy overrides for editable ops via
  `copyWith` + `store.updateSettings`; the codec preserves both; mode label remains
  `assist` (D8 intact).
- **D8a-3**: drop `architectureReview` from the ACTIVE set (amends D2/D3).

| Consequence | Detail |
|---|---|
| Security | All three options keep the pilot read-only and the other 16 ops fail-closed; D8a-2 adds exactly one editable-op grant, within contract rules |
| Compatibility | No schema change; the preset is app-side construction; codec round-trips it |
| Implementation | D8a-2: two-line `copyWith`; D8a-1: none; D8a-3: amends D2/D3 wording |

**Status: UNRESOLVED** (D8a sub-decision required before pilot implementation).

---

## Approval block (for PO use)

| Decision | Approved / Rejected / Amended | Signature | Date |
|---|---|---|---|
| D1 | | | |
| D2 | | | |
| D3 | | | |
| D4 | | | |
| D5 | | | |
| D6 | | | |
| D7 | | | |
| D8 (incl. D8a-x) | | | |

Notes: approvals apply to the option numbers above. Any amendment that changes the
frozen contract (`docs/api_contract.md`) also requires a contract-version bump.
Implementation of any approved combination remains gated behind a separate explicit
authorization to start Phase 10.
