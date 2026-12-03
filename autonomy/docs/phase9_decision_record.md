# Phase 9 — Product Owner Decision Record (Autonomy Integration, D1–D8)

**Record status: PO APPROVED — Phase 9 finalized 2026-12-02.** All decisions below
are **APPROVED** by explicit Product Owner authorization; the "Options" and
"Recommendation" sections are retained as the audit trail of what was considered.
Sources (authoritative): `autonomy/docs/api_contract.md` (frozen v1.0.0 contract),
`autonomy/docs/integration_design.md` (Phase 9 design, reconciled to this record).

**Approved decisions (summary):**
- **D1: Option A** — `SharedPreferencesPersistence` initially.
- **D2: Pilot operations only** (`taskPlanning`, `architectureReview` mapped); all
  other operations remain RESERVED and fail-closed.
- **D3: Read-only pilot** — AccountSheet placement; higher autonomy modes hidden.
- **D4: Defer write-approval UX** — read-only pilot only.
- **D5: Option B** — `runId`/`correlationId` metadata with AuditTrail bridge, subject
  to verified API compatibility. No audit persistence expansion.
- **D6: Owner-only access** for the initial pilot. No student, parent or manager access.
- **D7: Package defaults** 10/12/2/60.
- **D8: Assist mode.**
- **D8a: Option 1** — use `ModeTemplates.assist` exactly as defined. Do not grant
  `architectureReview` through a custom preset. Keep it approval-gated.

**Contract note on D8a (recorded for precision):** `api_contract.md` §6 does permit
policy overrides for editable ops via `copyWith` + `store.updateSettings`; the PO was
aware and still selected template-as-is (D8a-1). Therefore `architectureReview`
remains approval-gated in the pilot; no workaround is applied.

**Phase 10 (pilot implementation) still requires separate explicit authorization.**

**Amendment note:** this record amends one factual point in `integration_design.md`
§4/§9 (docs only, no code change): `architectureReview` is **not** part of
`ModeTemplates.assist` (assist = 6 ops; `architectureReview` ∈ semiAutonomous).

Decision dependencies: D2 ↔ D8a (active op set vs pilot preset) · D3 ↔ D6 (surface
placement vs role gating) · D4 ↔ D6 (approver roles) · D1 ↔ D5 (audit persistence) ·
D8a-3 amends D2 (rejected, see D8a).

---

## D1 — Persistence backing

**Options**
- **A**: `SharedPreferencesPersistence` (package-owned key `autonomy_settings_v1`).
- **B**: app-side `HiveAutonomyPersistence` on `DurableKeyValueStore`, namespace
  `'autonomy'` (key `autonomy::settings_v1`), implementing the package's
  `Persistence` port in `lib/platform/data/`.

**Recommendation (was PROPOSED, now APPROVED): A initially.** Zero new app code;
already covered by package tests including restart round-trip through a reopened
store. B remains the target-state recommendation (app convention is Hive;
`shared_preferences` is otherwise unused by app code).

| Consequence | Detail |
|---|---|
| Security | Identical fail-closed/quarantine behavior either way (package-level). A: settings are device-global, not tenant-partitioned — acceptable for device-level config; B would allow per-tenant partitioning if ever required |
| Compatibility | Serialized payload identical (flat schema v1); A→B later needs a one-time migration (read SharedPreferences → write Hive → remove old key); codec unaffected |
| Implementation | A: none. B: ~30-line adapter + `di.dart` wiring + tests |

**Status: APPROVED — Option A.** (B remains available as a future decision; migration
timing open at that point.)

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

**Status: APPROVED — pilot operations only.** `taskExecution`/`autoContinue` and all
other RESERVED operations require a **new** PO decision before any future mapping.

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

**Status: APPROVED — read-only pilot; AccountSheet placement; higher modes hidden.**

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

**Status: APPROVED — defer write-approval UX; read-only pilot only.** The §5
Confirm/Cancel dialog ships solely for the approval-gated `architectureReview`
requests (a read-only op); write-approval UX (approver roles, expiry, batching,
denial side-effects) is out of pilot scope and requires a new PO decision.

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

**Status: APPROVED — Option B (no audit persistence expansion; option (c) rejected).**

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

**Status: APPROVED — Owner-only for the initial pilot; no student, parent or manager
access.** Per-tenant enablement is not required for an Owner-only pilot and is not
approved (future decision if needed).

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

**Status: APPROVED — package defaults 10/12/2/60.**

## D8 — Pilot mode preset

**Options**: **(a)** [PROPOSED, per given default] `assist`; (b) `manual`;
(c) higher modes.

**Recommendation (PROPOSED): (a) `assist`** — `taskPlanning` ∈ `ModeTemplates.assist`
and is `Allowed` inside started runs. **However** `architectureReview` ∉
`ModeTemplates.assist` ⇒ fail-closed `RequiresApproval` unless a preset override is
used:
- **D8a-1**: keep template as-is → `architectureReview` always requires approval in
  the pilot (each use human-approved).
- **D8a-2**: assist-derived pilot preset —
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

**Status: APPROVED — assist mode, with D8a Option 1.**
**D8a — APPROVED: Option 1 (D8a-1).** Use `ModeTemplates.assist` exactly as defined;
**do not** grant `architectureReview` through a custom preset (D8a-2 and D8a-3 are
rejected). The frozen contract (`api_contract.md` §6) does explicitly permit
`copyWith` policy overrides for editable ops — the PO selected template-as-is
nonetheless; therefore `architectureReview` stays approval-gated
(`RequiresApproval`) in the pilot, resolved per use through the §5 dialog.
- **D8a-1** [APPROVED]: keep template as-is → `architectureReview` always requires approval in
  the pilot (each use human-approved).
- **D8a-2** [REJECTED]: assist-derived pilot preset —
  `ModeTemplates.createSettingsForMode(assist).copyWith(editableOperations: +architectureReview, operationPolicies: +architectureReview: notRequired)`.
  The frozen contract explicitly permits policy overrides for editable ops via
  `copyWith` + `store.updateSettings`; the codec preserves both; mode label remains
  `assist` (D8 intact).
- **D8a-3** [REJECTED]: drop `architectureReview` from the ACTIVE set (amends D2/D3).

---

## Approval block (for PO use)

| Decision | Approved / Rejected / Amended | Signature | Date |
|---|---|---|---|
| D1 | **APPROVED — Option A** | Product Owner authorization (Phase 9 finalization) | 2026-12-02 |
| D2 | **APPROVED — pilot operations only; others RESERVED, fail-closed** | Product Owner authorization (Phase 9 finalization) | 2026-12-02 |
| D3 | **APPROVED — read-only pilot; AccountSheet placement; higher modes hidden** | Product Owner authorization (Phase 9 finalization) | 2026-12-02 |
| D4 | **APPROVED — defer write-approval UX; read-only pilot only** | Product Owner authorization (Phase 9 finalization) | 2026-12-02 |
| D5 | **APPROVED — Option B; no audit persistence expansion** | Product Owner authorization (Phase 9 finalization) | 2026-12-02 |
| D6 | **APPROVED — Owner-only initial pilot** | Product Owner authorization (Phase 9 finalization) | 2026-12-02 |
| D7 | **APPROVED — package defaults 10/12/2/60** | Product Owner authorization (Phase 9 finalization) | 2026-12-02 |
| D8 | **APPROVED — assist mode, with D8a Option 1 (D8a-1); D8a-2/D8a-3 rejected** | Product Owner authorization (Phase 9 finalization) | 2026-12-02 |

Notes: approvals apply to the option numbers above. Any amendment that changes the
frozen contract (`docs/api_contract.md`) also requires a contract-version bump.
Implementation of any approved combination remains gated behind a separate explicit
authorization to start Phase 10.

---

## Phase 10 closure record (2026-12-03 — closure review)

Phase 10 was subsequently authorized and implemented as the read-only pilot, then
independently audited and remediated (findings F1–F10). All quality gates green:
package 171/171, app 973/973, `dart analyze` clean both, boundary checker PASS.
Frozen contract §1–§8 verified byte-identical since the pre-Phase-10 baseline
(only additive §9 trace identifiers were added, per D5). **No decision above
(D1–D8a) was changed by Phase 10.**

**PENDING PO APPROVAL — D2/D8a composition interpretation.** D2 requires the 16
non-pilot operations to "remain RESERVED and fail-closed"; D8a-1 keeps
`ModeTemplates.assist` exactly as defined, under which the **engine** authorizes
five non-pilot operations (`taskExecution`, `codeModification`, `bugFixing`,
`testExecution`, `documentationUpdates`) as `Allowed` inside a started run. The
implemented posture resolves this as **surface-level fail-closed (reading ii)**:
the pilot controller refuses every operation outside
`{taskPlanning, architectureReview}` (`StateError`, fail-closed — no run record,
no grant path), while the engine contract is untouched. This is the only reading
under which D2 and D8a-1 are both satisfiable without amending either approved
decision; the composition is locked by test (`test/autonomy_pilot_test.dart`:
D2-over-D8a, 18-op controller matrix, engine-level assist/manual matrices,
no-bypass source scan). This entry records the interpretation as **pending
Product Owner confirmation**; confirming it does not amend D2 or D8a. If reading
(i) — engine-level fail-closed for all 16 — was intended, D8a-1 cannot stand as
approved and a new PO decision is required.

Remaining Phase 10 follow-ups (none blocking closure):
- Design-doc §11 item 5 is **N/A by design**: a read-only pilot has no
  settings-save call site, so no persistence-failure SnackBar path exists; the
  only write path is boot, which is non-fatal with telemetry
  (`autonomy-pilot-unavailable`) and covered by test.
- Design-doc §11 item 6 is **partially covered**: quarantine + defaults are proven
  by package tests and surface as `liboora.autonomy.corruptionQuarantine` facts in
  the mirrored audit trail; no run-log quarantine display was built (new scope —
  the approved §9 page design lists mode, budget, run log, run start/end only).
- As-built filename: `lib/app/shared/autonomy_pilot_page.dart` (the §9 design
  table proposed `autonomy_settings_page.dart`; same approved scope).
