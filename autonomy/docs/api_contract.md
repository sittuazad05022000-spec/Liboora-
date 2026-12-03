# Autonomy Package — Public API Contract (Frozen v1.0.0)

Status: **FROZEN** (Phase 9). Scope: `autonomy/` standalone Dart package, `pubspec.yaml`
version `1.0.0`, `description: Autonomy Control Plane v1.1`. This document defines the
stable surface, exact input/output contracts, error semantics, and versioning policy.
Any change beyond what is listed here requires a new schema/contract version and
Product Owner approval.

Entry point: `package:autonomy/autonomy.dart` (sole public export surface; all
implementation under `lib/src/` is private).

---

## 1. Exported types

| Export | Kind | Stability |
|---|---|---|
| `AutonomyBudget` | model (immutable) | frozen |
| `AutonomyMode` | enum: `manual, assist, semiAutonomous, fullyAutonomous, unrestricted` | frozen (additions are breaking) |
| `ApprovalPolicy` | enum: `notRequired, requireApproval` | frozen |
| `AutonomyOperation` | enum: 18 values (see §4) | frozen (additions are breaking) |
| `AuthorizationDecision` | enum: `allowed, blocked, requiresApproval` | frozen |
| `AutonomySettings` | model (immutable snapshots) | frozen |
| `AuthorizationResult` | sealed: `Allowed` / `Blocked` / `RequiresApproval` | frozen |
| `ApprovalRequest` | model (immutable) | frozen |
| `ModeTemplates` | static mode presets | frozen |
| `SettingsCodec` | codec (flat schema v1) | frozen |
| `SecurityFloors` | static floor set + `check` | frozen |
| `ApprovalEngine` | pure decision function | frozen |
| `BudgetTracker` | per-run budget enforcement | frozen |
| `ApprovalResolution` | enum: `granted, denied` (in `run_controller.dart`) | frozen |
| `AutonomyRunController` | run lifecycle + authorization | frozen |
| `Persistence` | abstract port: `initialize/read/write/close` | frozen |
| `InMemoryPersistence` | adapter | frozen |
| `SharedPreferencesPersistence` | adapter (key `autonomy_settings_v1`) | frozen |
| `AutonomyStore` | durable settings store + run-record log | frozen |
| `AuditEntryType` | enum: 7 values | frozen |
| `AuditEntry` | immutable audit record | frozen |
| `AuditLog` | in-memory audit log (cap 500) | frozen |

---

## 2. Data contracts

### 2.1 Serialized settings — flat schema v1 (exact)

```json
{
  "schemaVersion": 1,
  "mode": "assist",
  "permissions": ["taskExecution", "taskPlanning"],
  "approvals": {"taskExecution": "notRequired", "taskPlanning": "notRequired"},
  "budget": {
    "maxTasksPerRun": 10,
    "maxStepsPerTask": 12,
    "maxFixAttempts": 2,
    "maxRunMinutes": 60
  }
}
```

- Exactly five top-level keys. No nested `settings` wrapper.
- `permissions`: names of `AutonomyOperation.isEditable` ops only.
- `approvals`: editable ops only; values are `ApprovalPolicy.name`.
- Hard-approval ops (`gitPush, prMerging, productionDeployment, externalActions`)
  and security-floor ops (`forcePush, secretAccess, auditDisabling, approvalBypass`)
  are **stripped** in both directions (encode and decode).
- Clamping ranges on decode: `maxTasksPerRun 1..1000` (default 10),
  `maxStepsPerTask 1..1000` (default 12), `maxFixAttempts 0..10` (default 2),
  `maxRunMinutes 1..1440` (default 60). Integral doubles are accepted via `toInt()`.

### 2.2 Codec strictness (`SettingsCodec.decode`)

- Invalid `mode` → `FormatException`.
- Unsupported `schemaVersion` (>1) or non-numeric (`bool`/`String`) → `FormatException`.
- Non-numeric budget value → `FormatException`. Malformed `permissions`/`approvals`/`budget`
  containers → `FormatException`.
- `schemaVersion: 0` → v0 migration: missing fields derive from
  `ModeTemplates.createSettingsForMode(mode)`; explicitly supplied valid
  permissions/approvals/budget are preserved (not defaulted); control characters
  sanitized first.
- Unknown operation names and non-editable names are silently dropped.
- Unknown policy strings default to `requireApproval` (fail-closed).
- **Returned collections are unmodifiable** (`Set.unmodifiable` / `Map.unmodifiable`).

### 2.3 Legacy JSON path (`AutonomySettings.fromJson` / `AutonomyBudget.fromJson`)

Lenient (defaults on unknowns), `num`-tolerant, **does not clamp**. Not the approved
persistence path; used for in-memory/aux serialization only. Marked as a documented
remaining risk (see integration design §8).

### 2.4 Authorization results

- `Allowed(operation)` — caller may proceed this tick.
- `Blocked(operation, reason)` — must not proceed; reason is display-safe.
- `RequiresApproval(operation, request)` — must not proceed until a human resolves
  `request` through `AutonomyRunController.resolveApproval`.
- `ApprovalRequest`: `{operation, reason, requestedAt: DateTime, requestedBy: String?}`,
  serializable via `toJson`/`fromJson`; `fromJson` throws `FormatException` on unknown
  operation names.

### 2.5 Audit entries

`AuditEntry {timestamp, type, message, metadata?}` — 7 types:
`storageAnomaly, corruptionQuarantine, operationApproved, operationBlocked,
approvalRequested, settingsChanged, budgetExceeded`.

| Type | Metadata keys |
|---|---|
| `corruptionQuarantine` | `rawPayload`, `reason` |
| `operationApproved` | `details` |
| `operationBlocked` | `reason` |
| `approvalRequested` | `reason` |
| `budgetExceeded` | `current`, `max` |
| `settingsChanged` | full `AutonomySettings.toJson()` |

`AuditLog` caps at `maxEntries = 500` (drop-oldest); `onEntry` callback fires per entry.

---

## 3. Behavioral contracts

### 3.1 `AutonomyStore`

- **Lifecycle**: `initialize()` → loads/decodes persisted settings, adopts them.
  Throws `StateError` if called after `close()`. `settings` getter throws
  `StateError` before `initialize` or after `close`.
- **Write path**: `saveSettings` encodes to the flat schema and writes atomically via a
  serialized FIFO queue. All queued writes execute **in enqueue order, one at a time**
  (single drain loop). Returns a future that completes when *that* write persisted.
- **Failure**: persistence write failure → records `storageAnomaly`, rethrows the
  original error, queue continues (no poisoning). Corrupt persisted data on load →
  `corruptionQuarantine` + `storageAnomaly` entries, defaults loaded (never crashes).
- **`updateSettings`**: persists first, then adopts in memory; on failure the in-memory
  state is unchanged.
- **`close()`**: drains all queued writes, then closes persistence, then
  `isInitialized = false`. All subsequent operations throw `StateError` (fail-closed).
- **`appendRunRecord`**: raw strings, unparsed, capped at `maxRunRecords = 500`
  (drop-oldest). `runRecords` getter returns an unmodifiable view.

### 3.2 `ApprovalEngine.evaluate` — decision order (fail-closed)

1. Security floor op → `Blocked` (never authorizable, non-configurable).
2. Hard-approval op → `RequiresApproval` (always, in every mode).
3. `taskExecution` in `manual` mode without an explicitly started run → `Blocked`.
4. Not granted OR policy `requireApproval` → `RequiresApproval`.
5. Otherwise → `Allowed`.

Granting requires **both** membership in `editableOperations` **and** no
`requireApproval` policy. No policy entry ⇒ `RequiresApproval`.

### 3.3 `BudgetTracker`

- Throws `StateError` on misuse (`beginTask` while task open; `endTask`/`recordStep`/
  `recordFixAttempt` with no open task).
- Consumption past a limit returns `false` and emits `budgetExceeded`; limits are
  checked with `>=` (exactly-at-limit blocks).
- Time budget via injectable clock; `elapsed.inMinutes >= maxRunMinutes` exhausts.
- Degenerate budgets (constructed `0`/negative, bypassing the codec) fail closed.
- Steps and fix attempts reset per task (`beginTask`); task budget is per tracker.

### 3.4 `AutonomyRunController`

- `start()`/`end()`: strict lifecycle; double start / end-without-start → `StateError`.
  All operations (`authorize`, `beginTask`, `endTask`, `recordStep`,
  `recordFixAttempt`, `budget`, `resolveApproval`) throw `StateError` when not running.
- `authorize(op)`: time budget first (blocked + `budgetExceeded` + `operationBlocked`
  audits + run record), then the engine with `isExplicitlyStartedRun: true`.
  **Every decision is audited and recorded** (`<op>:allowed|blocked|approvalRequested`).
- `resolveApproval(request, approved)`: **only requests issued by `authorize` during
  the current run**; unknown/forged/stale requests → `StateError` (never audited as
  granted). Issues are cleared on `end()`. Outcome audited and recorded
  (`<op>:approvalGranted|approvalDenied`), returns `ApprovalResolution`.
- `settings` is a construction-time snapshot; mid-run setting changes apply to the
  *next* controller.
- Run records: `run:start` first, `run:end` last.

---

## 4. Operation taxonomy (frozen)

| Category | Operations | Rule |
|---|---|---|
| Editable (10) | `taskPlanning, taskExecution, autoContinue, codeModification, bugFixing, testExecution, architectureReview, documentationUpdates, gitCommit, prCreation` | grantable via settings; policies configurable |
| Hard-approval (4) | `gitPush, prMerging, productionDeployment, externalActions` | always `RequiresApproval`, non-configurable |
| Security floor (4) | `forcePush, secretAccess, auditDisabling, approvalBypass` | always `Blocked`, non-configurable |

Categories are mutually exclusive and exhaustive (18 values).

---

## 5. Error contract

| Error | Meaning | Integration handling |
|---|---|---|
| `StateError` | programming/lifecycle misuse (store or controller) | bug: fix call site; do not catch-and-swallow |
| `FormatException` | malformed persisted payload (codec) / unknown op (ApprovalRequest.fromJson) | never surfaces from the store (quarantined internally); surfaces only from direct codec use |
| Underlying persistence error | storage failure | propagate to caller; already audited as `storageAnomaly` |

The store **never** substitutes silent defaults on write failure and **never** crashes
on corrupt reads.

## 6. Immutability contract

`AutonomySettings`, `AutonomyBudget`, `ApprovalRequest`, `AuthorizationResult`,
`AuditEntry` are immutable. Codec-decoded collections are unmodifiable. Callers must
treat template/`defaults()` collections as read-only. There is no setter path for
permissions/policies other than constructing a new `AutonomySettings` and calling
`store.updateSettings`.

## 7. Versioning policy

- `schemaVersion` gates decode: `0` → migrate, `1` → current, `>1`/invalid → reject.
- Future schema changes increment `currentSchemaVersion` and add a migration step;
  the flat top-level key set and field names are the compatibility surface.
- Enum additions (`AutonomyMode`, `AutonomyOperation`, `ApprovalPolicy`) are breaking
  changes to this contract and require Product Owner approval.

## 8. Known documented limits (not defects)

- Legacy `AutonomySettings.fromJson` path is lenient and unclamped (§2.3).
- Approval requests are re-resolvable within the same run; single-use semantics are a
  proposed future contract extension.
- No settings-change notification stream and no audit persistence (in-memory only).
- `resolveApproval` does not re-evaluate the engine; the caller must still have
  received `RequiresApproval` for the operation in the same run.

## 9. Post-v1.0.0 additive extension — trace identifiers (approved, backward-compatible)

Approved as decision D5 of the Phase 9 decision record (`phase9_decision_record.md`).
This section documents an approved **additive** change made AFTER the v1.0.0 freeze;
the frozen sections §1–§8 remain unchanged and authoritative for existing callers.
Schema v1 and the seven `AuditEntryType` values are untouched.

### 9.1 `AutonomyRunController`

- New optional constructor parameter `String? runId`. When non-null, every run record
  emitted through `onRunRecord` is prefixed `'$runId:'` (e.g. `run-42:run:start`).
  When null, run records are byte-identical to v1.0.0.
- `authorize` and `resolveApproval` accept an optional named `String? correlationId`.
  When `runId` and/or `correlationId` are present, audit entries produced by those
  calls carry a `metadata` map `{runId?, correlationId?}` merged alongside the
  existing fixed keys (`details`/`reason`/`current`/`max`). When both are absent, no
  trace keys are added and the metadata shape is byte-identical to v1.0.0.

### 9.2 `AuditLog` record helpers

`recordOperationApproved`, `recordOperationBlocked`, `recordApprovalRequested` and
`recordBudgetExceeded` accept an optional named `Map<String, dynamic>? metadata`,
merged after the helper's fixed keys (caller metadata wins on key collision).
`add`, the entry type set and the JSON shapes in §2 are unchanged.

### 9.3 Non-goals (unchanged)

No audit persistence, no new entry types, no settings API change, no engine-behaviour
change. Trace identifiers are observability data only and are never used in any
authorization decision.
