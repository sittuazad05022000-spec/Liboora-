/// **Composition Root.**
///
/// The single place in the codebase permitted to know both a port and its
/// adapter. Every `new` of an infrastructure type happens here; nothing above
/// this file imports an adapter. Swapping the in-memory stores for Firestore
/// is a change to this file and nothing else — that is the payoff of the
/// dependency rules in LIBOORA_MODULE_DEPENDENCY_MATRIX.md.
///
/// It is also the only file allowed to call `MutableTenantContext.enter`.
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:autonomy/autonomy.dart' as autonomy;
import 'package:liboora_contracts/liboora_contracts.dart';

import '../domain/library/attendance/attendance.dart';
import '../domain/library/enrollment/enrollment.dart';
import '../domain/library/fee/fee.dart';
import '../domain/library/membership/membership.dart';
import '../domain/library/policy/policy.dart';
import '../domain/library/seating/seating.dart';
import '../domain/person/person.dart';
import '../domain/social/social.dart';
import '../platform/analytics/analytics.dart';
import '../platform/audit/audit.dart';
import '../platform/business/business.dart';
import '../platform/data/data.dart';
import '../platform/event/event.dart';
import '../platform/identity/identity.dart';
import '../platform/observability/observability.dart';
import '../platform/services/services.dart';
import '../platform/tenancy/tenancy.dart';
import 'clock.dart';
import 'account_store.dart';
import 'codecs.dart';
import 'dob_migration.dart';
import 'session_store.dart';

/// Branch display facts, flattened for the UI.
///
/// A deliberate duplicate of BC-06's `BranchDisplay` **fields**, not of its
/// type. `app` may not import `domain/library` (manifest L534 lists it under
/// `ports:`, not `imports:`), so handing the domain type straight to a widget
/// would be a boundary violation. This carries the same three facts across
/// that seam without `app` naming a rank-8 type.
///
/// ⛔ It has no behaviour and no invariant. If it ever grows either, it has
/// become a model and belongs behind a real port instead.
final class BranchView {
  const BranchView({
    required this.id,
    required this.name,
    required this.address,
  });

  final BranchId id;
  final String name;
  final String address;
}

/// Everything the app needs, assembled once.
final class AppContainer {
  AppContainer._({
    required this.tenantContext,
    required this.clock,
    required this.ids,
    required this.telemetry,
    required this.events,
    required this.entitlements,
    required this.idempotency,
    required this.jobs,
    required this.fileAccess,
    required this.sync,
    required this.audit,
    required this.autonomyStore,
    required this.analytics,
    required this.policies,
    required this.branches,
    required this.students,
    required this.membershipConfig,
    required this.directoryConfig,
    required this.memberships,
    required this.membershipPlans,
    required this.membershipValidity,
    required this.attendance,
    required this.seatLayouts,
    required this.seatAllocations,
    required this.seatMap,
    required this.ledgers,
    required this.outstanding,
    required this.studentDirectory,
    required this.membershipReads,
    required this.feeReads,
    required this.seatingReads,
    required this.identities,
    required this.identityService,
    required this.accountResolution,
    required this.socialPresences,
    required this.messagingEnforcement,
    required this.auth,
    required this.sessionStore,
    required this.accountStore,
    required this.enrollStudent,
    required this.restoreStudent,
    required this.createMembership,
    required this.renewMembership,
    required this.activateMembership,
    required this.voidMembership,
    required this.expireDueMemberships,
    required this.upgradeMembership,
    required this.reconciliation,
    required this.checkIn,
    required this.checkOut,
    required this.assignSeat,
    required this.releaseSeat,
    required this.raiseFeeDue,
    required this.collectFee,
    required this.tenants,
    required this.studentAccountLinks,
  });

  // ── Kernel adapters ──────────────────────────────────────────────
  final MutableTenantContext tenantContext;
  final MutableClock clock;
  final IdGenerator ids;
  final ConsoleTelemetry telemetry;

  // ── Capability platforms ─────────────────────────────────────────
  final EventBus events;
  final EntitlementService entitlements;
  final IdempotencyService idempotency;

  /// The `platform/services:job_runtime` port declared at
  /// `tool/module_dependencies.yaml` L338, which `FIL-XC-017` obliges the File
  /// & Media module to consume rather than reimplement.
  ///
  /// Typed to the **port**, not to [InProcessJobRuntime], deliberately. The V1
  /// adapter is in-process and does not survive a restart (`ADR-0058` §7); the
  /// whole point of naming the abstraction here is that replacing it with a
  /// durable queue stays a change to this file alone.
  final JobRuntime jobs;

  /// The `platform/services:files` port (manifest **L242**) — the `E-22`
  /// boundary made executable by `ADR-0059`.
  ///
  /// Port-typed, so no consumer can reach past it to the in-memory adapter and
  /// so replacing it with a storage-backed implementation stays a change to
  /// this file. `FIL-FR-006` is enforced inside it: a caller whose bounded
  /// context is absent from BC Map L331's consumer list is refused.
  final FileAccess fileAccess;

  final OfflineSyncEngine sync;
  final AuditTrail audit;

  /// The Autonomy Control Plane pilot store (Task D10 pilot, decision D1–D8a).
  ///
  /// The composition root owns every `new` of an adapter: the store is
  /// assembled here, wired to the shared [AuditTrail] through the D5 bridge,
  /// and seeded to `assist` mode on first boot (D8). It is declared here so
  /// `app` consumes the store through the container and never constructs an
  /// adapter of its own.
  final autonomy.AutonomyStore autonomyStore;

  /// `IMPL-407` — the nine `MM-CFG-*` configurables, typed.
  ///
  /// Port-typed so that when `BC-25` Configuration is implemented, replacing
  /// the default-carrying adapter stays a change to this file alone.
  final MembershipConfig membershipConfig;

  /// `IMPL-313` — the `LCFG-5` / `SMCFG-1` / `SMCFG-2` Member Directory
  /// configurables, typed.
  ///
  /// Port-typed so that when `BC-25` Configuration covers library settings,
  /// replacing the default-carrying adapter stays a change to this file alone.
  final StudentDirectoryConfig directoryConfig;
  final AnalyticsProjections analytics;

  // ── Domain repositories / read models ────────────────────────────
  final PolicyRepository policies;

  /// BC-06 branch display records. Architecture Owner decision Option 1 —
  /// the minimum display slice; NOT the PRD-002 LIB-9..11 registry.
  final BranchDisplayRepository branches;

  /// Branch display data projected for the UI.
  ///
  /// **Why this lives at the composition root and not in `app`.** `app`
  /// declares `domain/library` in `ports:`, not `imports:` (manifest L534),
  /// so an `app` file importing the BC-06 barrel is a boundary violation —
  /// measured: adding one moved the checker from 9 to 10 findings. The
  /// composition root is the one place permitted to know two modules, so the
  /// projection happens here and `app` receives a rank-agnostic [BranchView].
  ///
  /// ⚠ This is **not** the read model that `ADR-0012` (manifest L702–707)
  /// prescribes for `app → platform/tenancy` display data. That remedy
  /// remains **unimplemented and waived until 2027-03-31**, and no task in
  /// `PRD-013` owns it.
  List<BranchView> branchViews() => [
    for (final b in branches.allDisplays())
      BranchView(id: b.id, name: b.name, address: b.address),
  ];

  final StudentRepository students;
  final MembershipRepository memberships;

  /// `MM-FR-006` — the plan catalogue, a tenant/branch-scoped aggregate.
  final MembershipPlanRepository membershipPlans;

  final MembershipValidityReader membershipValidity;
  final AttendanceRepository attendance;
  final SeatLayoutRepository seatLayouts;
  final SeatAllocationRepository seatAllocations;
  final SeatMapService seatMap;
  final FeeLedgerRepository ledgers;
  final OutstandingBalanceService outstanding;

  // ── App-facing read ports (PRD-004 §3.4 wave 4) ───────────────────
  //
  // Rank-0 interfaces from `liboora_contracts`, adapted above from the
  // domain repositories. `app` consumes these — never a domain barrel —
  // which is what closes the nine `app → domain/library` boundary sites
  // (`TASK-D10` / ADR-0012 L181) by extraction rather than waiver.
  final StudentDirectoryPort studentDirectory;
  final MembershipReadPort membershipReads;
  final FeeReadPort feeReads;
  final SeatingReadPort seatingReads;

  /// BC-10 Global Person Identity (rank 7.5). Not tenant-partitioned: identity
  /// is global by construction and holds no tenant key (`SID-4.49`).
  final InMemoryPersonIdentityRepository identities;

  /// The `SPO-1` creation service, wired into `BC-18` through the rank-0
  /// [PersonIdentityFactory] port.
  final PersonIdentityService identityService;

  /// `E-11` — the sync account-resolution port. Resolves an [AccountId] to the
  /// `PersonId` and tenant roles an enrolling caller needs, without creating
  /// accounts (`SID-4.11`). Recovered verbatim from commit `86d8008`.
  final AccountResolution accountResolution;

  /// BC-11 social graph presence. A consumer of identity, never its owner.
  final InMemorySocialPresenceRepository socialPresences;

  /// BC-12's local enforcement read model and fail-closed send-time gate
  /// (`IMPL-1410`, `ADR-0065` §7.1). Fed only by the existing `E-14` event;
  /// creates no `BC-12` -> `BC-13` edge.
  final MessagingEnforcementProjection messagingEnforcement;

  // ── Identity ─────────────────────────────────────────────────────
  final AuthService auth;

  /// Persistence for the signed-in session (P1 session restore).
  ///
  /// Talks to `DurableKeyValueStore` directly rather than through a
  /// `TenantPartitionedStore`, because a session is what *establishes* the
  /// tenant scope — see `SessionStore` for why that is not an `X-13` hole.
  final SessionStore sessionStore;

  /// Persistence for the global account directory (`BC-18`, `ADR-0003`).
  ///
  /// Not tenant-partitioned, because an account is not a tenant-scoped row —
  /// see `AccountStore`. Tenant isolation lives in each account's `roles` map.
  final AccountStore accountStore;

  // ── Use cases ────────────────────────────────────────────────────
  final EnrollStudent enrollStudent;

  /// `SM-2.3` — restore of an archived Student Record. TR-1-only authority is
  /// enforced inside the use case via the PDP, never in UI.
  final RestoreStudent restoreStudent;
  final CreateMembership createMembership;

  /// `IMPL-424` — renewal (`MM-FR-080`..`MM-FR-092`).
  final RenewMembership renewMembership;

  /// `IMPL-425` — the expiry sweep. It MATERIALISES the status change;
  /// validity itself is decided at read time (`MM-FR-104`/`MM-FR-107`).
  /// `IMPL-431` / `MM-FR-054` — activation, emitting `MM-EVT-002`.
  final ActivateMembership activateMembership;

  /// `IMPL-431` / `MM-FR-078` — void before activation, emitting
  /// `MM-EVT-007`. Deliberately NOT named `cancelMembership`: `MM-FR-079`
  /// forbids presenting this as "cancel membership", and a container field
  /// name is the first place that slip would happen.
  final VoidMembership voidMembership;

  final ExpireDueMemberships expireDueMemberships;

  /// `IMPL-427` — upgrade (`MM-FR-093`..`MM-FR-102`).
  final UpgradeMembership upgradeMembership;

  /// `IMPL-416` / `MM-BR-004` — the visible reconciliation queue.
  final MembershipReconciliation reconciliation;
  final CheckInStudent checkIn;
  final CheckOutStudent checkOut;
  final AssignSeat assignSeat;
  final ReleaseSeat releaseSeat;
  final RaiseFeeDue raiseFeeDue;
  final CollectFee collectFee;

  /// Registered tenants. Built in [boot] and populated by the seeder; the
  /// store write guard consults it (TEN-BR-001).
  final List<Tenant> tenants;

  /// The plan catalogue of the tenant currently in scope.
  ///
  /// `MM-FR-006`/`MM-FR-007` made this an aggregate scoped to one tenant, so
  /// it is no longer a plain list held at the composition root: reading it
  /// without a tenant in scope throws `TenantContextMissing`, exactly like
  /// every other tenant-partitioned read. Ordered by name so a UI listing and
  /// a seeded index are both stable (`MM-FR-030`).
  List<MembershipPlan> get plans {
    final all = membershipPlans.all();
    all.sort((a, b) => a.name.compareTo(b.name));
    return all;
  }

  /// Phone number → the student record that account represents.
  ///
  /// The Identity Triad forbids deriving one id from another, so the link is
  /// explicit and stored rather than inferred. Backed by a tenant-partitioned
  /// durable store: a restored boot must still resolve the signed-in
  /// student's own record. An in-memory map here silently emptied on every
  /// restart (the seed ran only on the first boot), which stranded the
  /// student dashboard behind a null subject — found in the final audit and
  /// fixed by persisting the link like every other tenant-scoped row.
  final TenantPartitionedStore<String> studentAccountLinks;

  /// `E-11` — the student record behind a signed-in account's phone, or
  /// `null` when this account represents no enrolled student in the tenant.
  StudentRecordId? studentRecordIdForPhone(String phone) {
    final value = studentAccountLinks.get(phone);
    return value == null ? null : StudentRecordId(value);
  }

  /// Records the phone → student link for an account that cannot mint it
  /// itself. Overwriting is ordinary: re-enrolling the same number within
  /// the tenant re-points the link at the current record.
  void linkStudentAccount(String phone, StudentRecordId id) =>
      studentAccountLinks.put(phone, id.value);

  Tenant tenantById(TenantId id) =>
      tenants.firstWhere((t) => t.id == id, orElse: () => tenants.first);

  /// Resolve the Global Person Identity to record against a new enrollment,
  /// provisioning the account if reception is enrolling a walk-in student who
  /// has never signed in.
  ///
  /// **Why this lives at the composition root.** It spans `BC-18` (rank 4) and
  /// `BC-10` (rank 7.5). No domain or platform module may know both, so the
  /// orchestration belongs here — the one file already permitted to know a port
  /// and its adapter. Enrollment itself receives only a finished [PersonId] and
  /// is never given the means to create one (`SPO-1`, `SID-4.11`).
  ///
  /// The provisioned account is deliberately **role-less and unverified**:
  /// possession of the mobile number is the sole authentication factor
  /// (`MP-GBR-25`), and reception cannot prove it on the student's behalf. The
  /// student claims it at their own first sign-in (`E-11`). Creating it grants
  /// no access whatsoever — [AuthService.issueSession] refuses an account with
  /// no role in the tenant.
  ///
  /// Returns **both** ids: enrollment needs the account (`MP-GBR-01`) and the
  /// person behind it (`SID-4.17`), and the two are minted together here —
  /// never re-derived by a caller (`SPO-1`).
  (PersonId, AccountId) provisionIdentityForEnrollment({
    required String phone,
    required String displayName,
    DateTime? dateOfBirth,
  }) {
    for (final a in auth.accounts) {
      // An identity already exists for this number; enrollment reuses it. A
      // second library enrolling the same person yields a second
      // StudentRecord and the SAME PersonId — the asymmetry ID-5 depends on.
      if (a.phone == phone) {
        // Review follow-up (`ADR-0179`) — a captured DOB is not discarded
        // merely because the identity predates the desk visit. If BC-10 holds
        // none, the DOB is recorded now through BC-10's own write path:
        // first-wins (a different DOB than an already-owned one is a
        // conflict, never an overwrite; the same DOB is a no-op replay), so
        // reuse and ownership compose without either weakening the other.
        if (dateOfBirth != null) {
          identityService.recordDateOfBirth(
            personId: a.personId,
            dateOfBirth: dateOfBirth,
            recordedBy: tenantContext.actorId ?? 'system',
          );
        }
        return (a.personId, a.id);
      }
    }

    // MP-GBR-02: the account and its identity are created together. The
    // identity is minted first so that a failure leaves neither behind.
    final accountId = AccountId(ids.next('acc'));
    final personId = identityService.createFor(
      account: accountId,
      displayName: displayName,
    );
    // `ADR-0179` — the DOB belongs to BC-10. If reception captured one, it is
    // recorded on the identity through BC-10's own write path (first-wins,
    // conflict-on-different) before any caller can hold the pair.
    if (dateOfBirth != null) {
      identityService.recordDateOfBirth(
        personId: personId,
        dateOfBirth: dateOfBirth,
        recordedBy: tenantContext.actorId ?? 'system',
      );
    }
    auth.registerProvisionedAccount(
      Account(
        id: accountId,
        phone: phone,
        displayName: displayName,
        personId: personId,
        roles: const {},
      ),
    );
    return (personId, accountId);
  }

  /// `SM-3.2` — the complete walk-in registration orchestration. It spans
  /// `BC-18` (account), `BC-10` (identity) and `BC-01` (enrollment), which no
  /// lower module may know together (`SPO-1`), so it lives at the composition
  /// root beside [provisionIdentityForEnrollment], the step it extends.
  ///
  /// Returns an [EnrollmentOutcome] rather than throwing, so the desk can act
  /// on `SM-3.13` (duplicate → open the existing record) and `SM-3.14`
  /// (archived → offer restore) without try/catch policy decisions in UI.
  /// Authority is never weakened here: [EnrollStudent] still runs the PDP.
  ///
  /// The whole orchestration — identity provisioning included — sits inside
  /// the outcome boundary (review follow-up, `ADR-0179`): a provisioning
  /// refusal (a future DOB, a DOB that conflicts with an already-owned one)
  /// is a business outcome, surfaced as a [FailedOutcome] carrying the
  /// domain message. It can never emit `SM-EV-1` or allocate a number,
  /// because [EnrollStudent] has not run. Unexpected (non-`DomainError`)
  /// failures still throw — visibility preserved.
  Future<EnrollmentOutcome> registerWalkIn({
    required AccessRole actorRole,
    required IdempotencyKey idempotencyKey,
    required String fullName,
    required String phone,
    DateTime? dateOfBirth,
    bool? declaredMinor,
    GuardianLink? guardian,
  }) async {
    try {
      final (personId, accountId) = provisionIdentityForEnrollment(
        phone: phone,
        displayName: fullName,
        dateOfBirth: dateOfBirth,
      );
      final student = await enrollStudent(
        actorRole: actorRole,
        idempotencyKey: idempotencyKey,
        accountId: accountId,
        personId: personId,
        fullName: fullName,
        phone: phone,
        guardian: guardian,
        // `SM-4.5a` — a declaration is recorded only when reception captured
        // no DOB. When a DOB was captured, provisioning has already recorded
        // it or refused the registration, so BC-10 provably holds the
        // evidence here and the mutually exclusive declaration is neither
        // derived from nor stored (`SM-4.5` — evidence wins, never assertion).
        declaration: dateOfBirth == null && declaredMinor != null
            ? AgeDeclaration(
                isMinor: declaredMinor,
                declaredBy: tenantContext.actorId ?? 'system',
                declaredAt: clock.today(),
              )
            : null,
      );
      // `E-11` (student limb) — record the phone → student link the
      // signed-in surface resolves through. Persisted with the rest of the
      // tenant's data, so it survives a restart.
      linkStudentAccount(phone, student.id);
      return EnrolledOutcome(
        studentRecordId: student.id,
        enrollmentNumber: student.enrollmentNumber,
      );
    } on DomainError catch (e) {
      final existing = e.context['existingStudentRecordId'] as String?;
      if (existing != null) {
        // `SM-3.13` — carry the id so the desk opens the record instead of
        // retrying. The duplicate IS this phone's record in this tenant, so
        // the link is (re)pointed at it, which also repairs links for
        // records enrolled before the link was persisted.
        linkStudentAccount(phone, StudentRecordId(existing));
        return DuplicateOutcome(
          existingStudentRecordId: StudentRecordId(existing),
          message: e.message,
        );
      }
      final archived = e.context['archivedStudentRecordId'] as String?;
      if (archived != null) {
        // `SM-3.14` — the count travels so the desk can present it; the id
        // names the most-recently-archived record (`SM-3.14a`).
        return RestoreRequiredOutcome(
          archivedStudentRecordId: StudentRecordId(archived),
          archivedCount: (e.context['archivedCount'] as num?)?.toInt() ?? 1,
          message: e.message,
        );
      }
      return FailedOutcome(e.message);
    }
  }

  /// Enter a tenant scope. The ONLY caller permitted by the dependency rules.
  void enterScope({
    required TenantId tenant,
    required BranchId branch,
    String? actor,
  }) {
    tenantContext.enter(
      tenant: tenant,
      branch: branch,
      actor: actor,
      correlationId: ids.next('corr'),
    );
  }

  void leaveScope() => tenantContext.exit();

  /// Build, and optionally seed. Async because use cases publish events
  /// through the bus.
  ///
  /// [seeder] is injected rather than imported: see the note at the end of this
  /// method for why law L1 requires it.
  /// Build, restore and optionally seed.
  ///
  /// [durable] is the persistence adapter. It is a **parameter, not a
  /// constant**, for the same reason the seeder is: the technology choice
  /// belongs to whoever composes the application. `main.dart` supplies the
  /// Hive-backed adapter; a test supplies an in-memory one and gets identical
  /// write-through and restore behaviour without touching a filesystem.
  ///
  /// Passing nothing keeps the historical behaviour exactly — in-memory only —
  /// so every existing test and any caller that wants an ephemeral world is
  /// unaffected.
  /// Opens the durable adapter for the named box, falling back to memory.
  ///
  /// **Why this lives in `di.dart` and not in `main.dart`.** The composition
  /// root is the one place permitted to know both a port and its adapter, and
  /// `no_orphan_ports_test` enforces that literally: an adapter constructed
  /// anywhere else leaves the port looking unwired. Selecting the adapter is
  /// therefore this file's job, and `main.dart` only says *whether* it wants
  /// durability and under what box name.
  ///
  /// A failure to open is deliberately **not** fatal. Losing durability is
  /// bad; refusing to start is worse, because it turns a storage problem into
  /// a total outage. The caller is told which adapter it got via
  /// [DurableKeyValueStore] identity, and the reason is logged.
  static Future<DurableKeyValueStore> openDurableStore(String boxName) async {
    try {
      return await HiveKeyValueStore.open(boxName);
    } catch (error) {
      debugPrint(
        'Liboora: durable storage unavailable ($error). '
        'Continuing in memory — data will not survive restart.',
      );
      return InMemoryKeyValueStore();
    }
  }

  static Future<AppContainer> boot({
    ContainerSeeder? seeder,
    DurableKeyValueStore? durable,
    StudentDirectoryConfig directoryConfig =
        const DefaultStudentDirectoryConfig(),
  }) async {
    final tenantContext = MutableTenantContext();
    final clock = MutableClock();
    final ids = SequentialIdGenerator();
    final telemetry = ConsoleTelemetry(tenantContext);

    final events = EventBus(telemetry);
    // ADR-0012 wave 1 — the tier source is wired explicitly so the
    // TenantTierSource port has exactly one composition-root registration.
    final tierSource = RegisteredTierSource();
    final entitlements = EntitlementService(
      tenantContext,
      tierSource: tierSource,
    );
    final idempotency = IdempotencyService(tenantContext);
    // ADR-0058: the V1 adapter for the job_runtime port. Takes the clock so
    // the FIL-FR-095 deadline is measured against injected time and a test can
    // pin it, rather than reading the wall clock inside the adapter.
    final JobRuntime jobs = InProcessJobRuntime(clock);
    // ADR-0059: the E-22 enforcement point. Takes no tenant identifier — E-22
    // already serves the global-class consumer BC-10 (ADR-0016), so a mandatory
    // tenant parameter would be unsatisfiable there and would breach
    // TEN-FR-018.
    final FileAccess fileAccess = InProcessFileAccess();
    final sync = OfflineSyncEngine();
    final audit = AuditTrail(
      idGen: ids,
      clock: clock,
      tenantContext: tenantContext,
    );
    final analytics = AnalyticsProjections(clock)..register(events);
    // IMPL-1410 / ADR-0065 §7.1. Subscribes to safety.EnforcementActionTaken
    // only. Freshness is NOT declared here: until the stream is observed live
    // the gate fails closed, which is the intended cold-start posture rather
    // than an oversight (TSF-FR-031, SID-4.56).
    final messagingEnforcement = MessagingEnforcementProjection(
      clock,
      telemetry,
    );
    events.subscribe(
      kEnforcementActionTaken,
      messagingEnforcement.apply,
      consumer: 'messaging-enforcement',
    );

    // IMPL-438 / MM-NFR-009 — audit over E-20, fire-and-forget and
    // outbox-backed.
    //
    // Wired HERE rather than inside platform/audit on purpose. §6 grants
    // platform/audit (R5) only a contracts import, so subscribing inside it
    // would need platform/event (R3) — an upward edge, the same one
    // platform/analytics now avoids through the R0 EventStream port
    // (ADR-0012 wave 1). The composition root is the sanctioned place to
    // know two modules, so this costs no new debt.
    //
    // Subscribing on the bus is also what makes §17's "MUST NOT call audit
    // synchronously" structurally true: the domain has no audit reference to
    // call, and delivery happens during drain, after the emitter's
    // transaction has committed.
    events.subscribe(
      'membership.*',
      audit.recordDomainFact,
      consumer: 'audit-bc24',
    );

    // `SM-EV-1`/`SM-EV-2` — the enrollment context's facts ride the same
    // E-20 outbox into the audit trail. Subscribed here for the same reason
    // as `membership.*`: the composition root is the sanctioned place to
    // know two modules.
    events.subscribe(
      'enrollment.*',
      audit.recordDomainFact,
      consumer: 'audit-bc01',
    );

    // ATT-FR-129 / SEAT-FR-233-234 / FEE-FR-… — the attendance, seating and
    // fee contexts' facts ride the SAME outbox into the same trail. Each
    // subscription below is the audit side of an edge the BC Map already
    // declares (audit observes every committed library fact, not just
    // membership's), and each is wired here for the same reason as above.
    // `CollectFee` itself holds no AuditSink — E-20 forbids the domain from
    // calling audit inside its own transaction; the `fee.*` facts it
    // publishes are the record's source instead.
    events.subscribe(
      'attendance.*',
      audit.recordDomainFact,
      consumer: 'audit-bc03',
    );
    events.subscribe(
      'seating.*',
      audit.recordDomainFact,
      consumer: 'audit-bc04',
    );
    events.subscribe(
      'fee.*',
      audit.recordDomainFact,
      consumer: 'audit-bc05',
    );

    // ── AUTONOMY CONTROL PLANE PILOT (Task D10, decisions D1–D8a) ────
    //
    // The D5 bridge: autonomy audit entries are mirrored into the shared
    // append-only [AuditTrail], which stays the single governance record.
    // The autonomy `AuditEntry` carries no BC-10 field, but the mirror still
    // filters detail through `kForbiddenAuditDetailKeys` — defence in depth,
    // because X-10 makes a mistake here permanent. Wired HERE for the same
    // reason as the bus subscriptions above: the composition root is the
    // sanctioned place to know two modules.
    //
    // The sentinel `TenantId('autonomy')` marks the mirror: autonomy is a
    // device-global control plane, not a tenant-scoped aggregate.
    final autonomyAuditBridge = autonomy.AuditLog(
      onEntry: (entry) {
        final detail = <String, Object?>{};
        final metadata = entry.metadata;
        if (metadata != null) {
          for (final e in metadata.entries) {
            if (kForbiddenAuditDetailKeys.contains(e.key)) continue;
            detail[e.key] = e.value;
          }
        }
        if (entry.message.isNotEmpty) {
          detail['message'] = entry.message;
        }
        // AUD-FR-007 — the autonomy entry's own timestamp is retained only as
        // a distinct, non-authoritative field. The shared trail stamps the
        // authoritative moment from its own clock in [AuditTrail.append].
        detail['sourceTimestamp'] = entry.timestamp.toIso8601String();
        audit.append(
          tenantId: const TenantId('autonomy'),
          actor: 'system',
          action: 'liboora.autonomy.${entry.type.name}',
          target: 'autonomy',
          detail: detail,
        );
      },
    );

    // D1 — SharedPreferencesPersistence when the boot is durable, mirroring
    // the container convention above (an ephemeral test gets an in-memory
    // store and the same behaviour). The adapter choice lives only here.
    final autonomyPersistence = durable == null
        ? autonomy.InMemoryPersistence()
        : autonomy.SharedPreferencesPersistence();
    final autonomyStore = autonomy.AutonomyStore(
      persistence: autonomyPersistence,
      auditLog: autonomyAuditBridge,
    );

    // A failure to initialize is deliberately **not** fatal, mirroring
    // [openDurableStore]: losing the pilot is bad; refusing to start the
    // app over it is worse. The store reports `isInitialized: false` and the
    // pilot surface says so instead of guessing.
    try {
      await autonomyStore.initialize();

      // D8 — seed `assist` mode exactly once, on the first boot. Detected by
      // value equality against the factory defaults: a persisted store keeps
      // whatever was saved before. `ModeTemplates.assist` is used verbatim
      // (D8a) — no custom preset, so `architectureReview` stays
      // approval-gated (D4) and every non-pilot operation is refused by the
      // pilot controller (D2), not by weakening the engine.
      if (autonomyStore.settings == autonomy.AutonomySettings.defaults()) {
        await autonomyStore.updateSettings(
          autonomy.ModeTemplates.createSettingsForMode(
            autonomy.AutonomyMode.assist,
          ),
        );
      }
    } catch (error) {
      debugPrint(
        'Liboora: autonomy pilot unavailable ($error). '
        'Continuing without it — the account sheet will say so.',
      );
      telemetry.log(
        LogLevel.warn,
        'autonomy-pilot-unavailable',
        fields: {'error': error.toString()},
      );
    }

    // ── TENANT REGISTRY + SUSPENSION GUARD (TEN-BR-001) ───────────
    //
    // The registry is built here, before any store, so the guard closure can
    // capture the very list the seeder populates: `_seedTenants` appends to
    // `container.tenants`, which is this list. A suspended tenant's writes
    // are refused at the single choke point every tenant-scoped mutation
    // passes through. An unknown tenant is allowed — TEN-BR-001 governs
    // suspended tenants only, and reads stay open (suspension freezes data,
    // it does not delete it).
    final tenantRegistry = <Tenant>[];
    void guardTenantWrites(TenantId tenantId) {
      for (final t in tenantRegistry) {
        if (t.id == tenantId && t.suspended) {
          throw DomainError(
            DomainErrorCode.tenantSuspended,
            'Tenant ${tenantId.value} is suspended; data writes are refused '
            'until the library is reinstated (TEN-BR-001).',
            context: {'tenantId': tenantId.value},
          );
        }
      }
    }

    // Tenant-partitioned stores. Every one of these refuses to answer
    // without a tenant in scope — cross-tenant leaks fail loud, not silent.
    //
    // BC-06 stores are persisted through the same codec discipline as the six
    // aggregates: a restored boot must still answer "what are this branch's
    // rules?" and "what is this branch called?" — an empty map here crashed
    // `session.branchInfo` on every restart (final-audit finding, fixed).
    final policyStore = TenantPartitionedStore<BranchPolicy>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'branch_policies',
      encode: durable == null ? null : encodeBranchPolicy,
      decode: durable == null ? null : decodeBranchPolicy,
      writeGuard: guardTenantWrites,
    );
    final branchDisplayStore = TenantPartitionedStore<BranchDisplay>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'branch_displays',
      encode: durable == null ? null : encodeBranchDisplay,
      decode: durable == null ? null : decodeBranchDisplay,
      writeGuard: guardTenantWrites,
    );
    final policies = PolicyRepository(policyStore);
    final branches = BranchDisplayRepository(branchDisplayStore);

    // The six persisted aggregates. Each store is handed the durable adapter,
    // a namespace and the codec for its own type; with `durable == null` all
    // three are absent and the store stays in memory, which is why this one
    // expression serves both the persistent app and an ephemeral test.
    //
    // The namespace strings are the durable schema. They are written once,
    // here, because a namespace typed at two call sites is a silent data-loss
    // bug the first time the two disagree.
    final studentStore = TenantPartitionedStore<StudentRecord>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : kStudentRecordsDurableNamespace,
      encode: durable == null ? null : encodeStudentRecord,
      decode: durable == null ? null : decodeStudentRecord,
      writeGuard: guardTenantWrites,
    );
    final membershipStore = TenantPartitionedStore<Membership>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'memberships',
      encode: durable == null ? null : encodeMembership,
      decode: durable == null ? null : decodeMembership,
      writeGuard: guardTenantWrites,
    );
    // MM-FR-006: the plan is a separate aggregate root, so it gets its own
    // store and its own durable namespace. Sharing one would make a single
    // transaction across both aggregates easy to write by accident.
    final membershipPlanStore = TenantPartitionedStore<MembershipPlan>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'membership_plans',
      encode: durable == null ? null : encodeMembershipPlan,
      decode: durable == null ? null : decodeMembershipPlan,
      writeGuard: guardTenantWrites,
    );
    final attendanceStore = TenantPartitionedStore<AttendanceDay>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'attendance_days',
      encode: durable == null ? null : encodeAttendanceDay,
      decode: durable == null ? null : decodeAttendanceDay,
      writeGuard: guardTenantWrites,
    );
    final seatLayoutStore = TenantPartitionedStore<SeatLayout>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'seat_layouts',
      encode: durable == null ? null : encodeSeatLayout,
      decode: durable == null ? null : decodeSeatLayout,
      writeGuard: guardTenantWrites,
    );
    final seatAllocationStore = TenantPartitionedStore<SeatAllocation>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'seat_allocations',
      encode: durable == null ? null : encodeSeatAllocation,
      decode: durable == null ? null : decodeSeatAllocation,
      writeGuard: guardTenantWrites,
    );
    final ledgerStore = TenantPartitionedStore<FeeLedger>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'fee_ledgers',
      encode: durable == null ? null : encodeFeeLedger,
      decode: durable == null ? null : decodeFeeLedger,
      writeGuard: guardTenantWrites,
    );

    // `E-11` — the phone → student link, persisted for the same reason the
    // aggregates are: the student subject resolution must survive a restart.
    final studentAccountLinksStore = TenantPartitionedStore<String>(
      tenantContext,
      durable: durable,
      namespace: durable == null ? null : 'student_account_links',
      encode: durable == null ? null : (s) => s,
      decode: durable == null ? null : (s) => s,
      writeGuard: guardTenantWrites,
    );

    // ── RESTORE, BEFORE ANYTHING ELSE TOUCHES A STORE ──────────────
    //
    // Runs here rather than after the container is built, so no use case can
    // observe a half-loaded world. No tenant scope is entered: restore is
    // tenant-agnostic by design (see TenantPartitionedStore.restore), because
    // the tenant is not known until sign-in.
    final restoredRows =
        studentStore.restore() +
        membershipStore.restore() +
        membershipPlanStore.restore() +
        attendanceStore.restore() +
        seatLayoutStore.restore() +
        seatAllocationStore.restore() +
        ledgerStore.restore() +
        policyStore.restore() +
        branchDisplayStore.restore() +
        studentAccountLinksStore.restore();

    final students = InMemoryStudentRepository(studentStore);
    // IMPL-407: BC-25 Configuration has no implementation yet, so the port is
    // satisfied by the adapter carrying PRD-005 §13.4's published defaults.
    // Task document L128 requires exactly this — build against the port with
    // a fake, never defer.
    const membershipConfig = DefaultMembershipConfig();
    // IMPL-313: LCFG-5/SMCFG-1/SMCFG-2 — BC-25 has no library-configuration
    // implementation yet, so the port arrives as the [directoryConfig]
    // parameter, defaulted to the frozen defaults (LCFG-5 Disabled, deny by
    // default). The parameter is the seam a test or a future BC-25 adapter
    // plugs into, the same wholesale replacement IMPL-407 anticipated.

    final memberships = InMemoryMembershipRepository(membershipStore);
    final membershipPlans = InMemoryMembershipPlanRepository(
      membershipPlanStore,
    );
    final membershipValidity = MembershipValidityService(
      memberships,
      membershipPlans,
      // MM-FR-077: a suspended student reports isValid: false for the
      // duration of the suspension, without the membership being mutated.
      enrollment: StudentRecordEnrollmentAcl(students),
    );
    final attendance = InMemoryAttendanceRepository(attendanceStore);
    final seatLayouts = InMemorySeatLayoutRepository(seatLayoutStore);
    final seatAllocations = InMemorySeatAllocationRepository(
      seatAllocationStore,
    );
    final ledgers = InMemoryFeeLedgerRepository(ledgerStore);
    final outstanding = OutstandingBalanceService(ledgers);

    // `E-07` / `FEE-FR-007` — membership facts raise fee dues (FROZEN
    // PRD-008 §11). The consumer is wired here, at the composition root,
    // because it spans BC-02 (the fact's producer) and BC-05 (the ledger its
    // write port owns): no lower module may know both.
    final feeDueFromMembership = FeeDueFromMembershipFacts(
      repo: ledgers,
      events: events,
      clock: clock,
      ids: ids,
      tenant: tenantContext,
    );
    events.subscribe(
      'membership.MembershipCreated',
      feeDueFromMembership.onMembershipCreated,
      consumer: 'fee-e07',
    );
    events.subscribe(
      'membership.MembershipRenewed',
      feeDueFromMembership.onMembershipRenewed,
      consumer: 'fee-e07',
    );
    final seatMap = SeatMapService(
      layouts: seatLayouts,
      allocations: seatAllocations,
      clock: clock,
      tenant: tenantContext,
    );

    const pdp = PolicyDecisionPoint();

    // ── ACCOUNT DIRECTORY (BC-18) ───────────────────────────────────
    //
    // One durable adapter for both stores, so the session and the directory it
    // depends on can never disagree about whether persistence exists. An
    // in-memory adapter when none was supplied keeps both fields
    // non-nullable.
    final persistence = durable ?? InMemoryKeyValueStore();
    final accountStore = AccountStore(persistence);
    final sessionStore = SessionStore(persistence);

    // Restored BEFORE AuthService is constructed, because the directory is an
    // input to authentication, not an output of it. `ADR-0003` makes accounts
    // global and cross-tenant, so this happens with NO tenant in scope —
    // correctly: tenant isolation for an account lives in its `roles` map, not
    // in where the record is stored.
    final accounts = <Account>[...accountStore.restoreAll()];

    // Counted separately from `accounts.length`: a directory of only corrupt
    // records must not look like a first launch and be seeded over.
    final persistedAccountCount = accountStore.persistedCount;

    // BC-10 Global Person Identity. Constructed BEFORE AuthService, because
    // account creation now depends on identity creation rather than the reverse
    // (ADR-0011). The dependency is expressed as the rank-0
    // PersonIdentityFactory port, so rank 4 never points upward at rank 7.5.
    //
    // ADR-0179 — identities now persist through the same durable adapter
    // (global keys, no tenant partition, `SID-4.49`), closing the pre-Option-C
    // gap where a restart silently emptied the identity directory that
    // restored accounts point at.
    final identities = InMemoryPersonIdentityRepository(
      durable: durable,
      encode: durable == null ? null : encodePersonIdentity,
      decode: durable == null ? null : decodePersonIdentity,
    );
    identities.restoreAll();
    final identityService = PersonIdentityService(
      repository: identities,
      clock: clock,
      ids: ids,
    );

    // `ADR-0179` Option C, Phase 3 — one idempotent transfer of every DOB the
    // v1 student rows still carry over to the BC-10 identity that owns it.
    // Runs AFTER the identity directory is restored (the transfer's write
    // path) and BEFORE the container is built (no use case may observe a
    // half-migrated world). Raw student rows are never written here; the old
    // `dateOfBirth` keys stay on disk until a row is next saved in v2, so the
    // pre-migration state remains recoverable by not running this migration.
    // Orphans are reported at boot, never guessed at.
    final dobMigration = migrateStudentDobToIdentities(
      durable: durable,
      identityService: identityService,
      identities: identities,
      recordActor: () => tenantContext.actorId ?? 'system',
    );
    if (dobMigration.hasOrphans) {
      debugPrint(
        'Liboora: DOB migration found ${dobMigration.orphans.length} student '
        'row(s) without a Global Person Identity — DOB left in place, not '
        'guessed: ${dobMigration.orphans.take(5).join(', ')}',
      );
    }

    final container = AppContainer._(
      tenantContext: tenantContext,
      clock: clock,
      ids: ids,
      telemetry: telemetry,
      events: events,
      entitlements: entitlements,
      idempotency: idempotency,
      jobs: jobs,
      fileAccess: fileAccess,
      sync: sync,
      audit: audit,
      autonomyStore: autonomyStore,
      analytics: analytics,
      policies: policies,
      branches: branches,
      students: students,
      membershipConfig: membershipConfig,
      directoryConfig: directoryConfig,
      memberships: memberships,
      membershipPlans: membershipPlans,
      membershipValidity: membershipValidity,
      attendance: attendance,
      seatLayouts: seatLayouts,
      seatAllocations: seatAllocations,
      seatMap: seatMap,
      ledgers: ledgers,
      outstanding: outstanding,
      studentDirectory: StudentDirectoryAdapter(
        students: students,
        memberships: memberships,
        outstanding: outstanding,
        clock: clock,
      ),
      membershipReads: MembershipReadAdapter(
        validity: membershipValidity,
        memberships: memberships,
        plans: membershipPlans,
        clock: clock,
      ),
      feeReads: FeeReadAdapter(ledgers: ledgers, outstanding: outstanding),
      seatingReads: SeatingReadAdapter(seatMap),
      identities: identities,
      identityService: identityService,
      accountResolution: AccountResolutionImpl(accounts),
      socialPresences: InMemorySocialPresenceRepository(),
      messagingEnforcement: messagingEnforcement,
      // P1 session restore. Shares one adapter with the account directory, so
      // a restored session is always validated against a directory from the
      // same storage.
      sessionStore: sessionStore,
      accountStore: accountStore,
      auth: AuthService(
        accounts,
        clock: clock,
        // Challenges are drawn from a secure source, never derived (F-02).
        random: SecureRandomSource(),
        ids: ids,
        // SID-4.11: identity is created in the same unit of work as the account.
        identities: identityService,
        // IMPL-020. The SMS transport is an external dependency (TRAI DLT
        // registration), so the only honest release wiring is "not
        // configured": the sign-in surface then says so instead of asking for
        // a code that can never arrive.
        //
        // Outside a product build the challenge is written to the developer
        // console. That is a transport terminating in a console, NOT a demo
        // account and NOT a guest mode — no account is created and no role is
        // granted, so MP-CON-11 is untouched. Swapping in the real gateway is
        // a change to this expression alone.
        // ONE adapter, whose own flag decides whether it is switched on. A
        // ternary between two adapters would register two implementations of
        // one port here, which is ambiguous wiring.
        // Every account added at runtime — by a first successful OTP, or by
        // reception provisioning a walk-in — is written through immediately.
        // A callback rather than a store: BC-18 is rank 4 and the adapter is
        // rank 2, so injecting a store would invert the dependency.
        onAccountChanged: accountStore.save,
        delivery: DebugConsoleOtpDelivery(
          enabled: !const bool.fromEnvironment('dart.vm.product'),
          sink: debugPrint,
        ),
      ),
      enrollStudent: EnrollStudent(
        repo: students,
        entitlements: entitlements,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
        // `E-13` — age derives from BC-10's identity directory (`SM-4.5`).
        identities: identities,
        // `SM-3.6` — tenant-scoped replay protection, adapter here.
        idempotency: EnrollmentIdempotencyAdapter(idempotency),
      ),
      restoreStudent: RestoreStudent(
        repo: students,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      createMembership: CreateMembership(
        repo: memberships,
        plans: membershipPlans,
        // E-01, through the ACL below -- BC-02 never imports BC-01.
        enrollment: StudentRecordEnrollmentAcl(students),
        config: membershipConfig,
        idempotency: MembershipIdempotencyAdapter(idempotency),
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      renewMembership: RenewMembership(
        repo: memberships,
        plans: membershipPlans,
        enrollment: StudentRecordEnrollmentAcl(students),
        // MM-FR-085/MM-FR-061: the boundary cases are decided against the
        // TENANT's business date, never the server's.
        calendar: TenantBusinessCalendar(membershipConfig.tenantTimezone),
        idempotency: MembershipIdempotencyAdapter(idempotency),
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      activateMembership: ActivateMembership(
        repo: memberships,
        calendar: TenantBusinessCalendar(membershipConfig.tenantTimezone),
        idempotency: MembershipIdempotencyAdapter(idempotency),
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      voidMembership: VoidMembership(
        repo: memberships,
        idempotency: MembershipIdempotencyAdapter(idempotency),
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      expireDueMemberships: ExpireDueMemberships(
        repo: memberships,
        calendar: TenantBusinessCalendar(membershipConfig.tenantTimezone),
        config: membershipConfig,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
      ),
      upgradeMembership: UpgradeMembership(
        repo: memberships,
        plans: membershipPlans,
        enrollment: StudentRecordEnrollmentAcl(students),
        calendar: TenantBusinessCalendar(membershipConfig.tenantTimezone),
        idempotency: MembershipIdempotencyAdapter(idempotency),
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      reconciliation: MembershipReconciliation(
        repo: memberships,
        calendar: TenantBusinessCalendar(membershipConfig.tenantTimezone),
        config: membershipConfig,
        clock: clock,
      ),
      checkIn: CheckInStudent(
        repo: attendance,
        validity: membershipValidity,
        policies: policies,
        idempotency: idempotency,
        sync: sync,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      checkOut: CheckOutStudent(
        repo: attendance,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      assignSeat: AssignSeat(
        allocations: seatAllocations,
        layouts: seatLayouts,
        validity: membershipValidity,
        entitlements: entitlements,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      releaseSeat: ReleaseSeat(
        allocations: seatAllocations,
        entitlements: entitlements,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      raiseFeeDue: RaiseFeeDue(
        repo: ledgers,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      collectFee: CollectFee(
        repo: ledgers,
        idempotency: idempotency,
        events: events,
        clock: clock,
        ids: ids,
        tenant: tenantContext,
        pdp: pdp,
      ),
      tenants: tenantRegistry,
      studentAccountLinks: studentAccountLinksStore,
    );

    // Law L1 (acyclic) is the one law with zero exceptions, and it is never
    // granted one by the Architecture Review Board. `di.dart` previously
    // imported `seed.dart` to call the seeder, while `seed.dart` imports
    // `di.dart` for `AppContainer` — a file-level cycle.
    //
    // Resolved by the documented pattern (MODULE_DEPENDENCY_MATRIX §8.2, port
    // inversion): the wiring declares *what* it needs — a function that
    // populates a built container — and the caller supplies it. `di.dart` now
    // names no seeder, so the edge points one way only: seed -> di.
    //
    // The parameter is optional because a container is valid unseeded; tests
    // that want an empty world simply pass nothing. `main.dart`, which is the
    // composition root and already knows both files, supplies the demo seeder.
    // ── DEMO DATA NEVER OVERWRITES REAL DATA ───────────────────────
    //
    // The seeder drives the real use cases, so running it over a restored
    // world would not merely duplicate rows — it would re-raise fees, re-punch
    // attendance and re-allocate seats against live aggregates, and
    // `assertNoOverlap`/`assertSeatFree` would start throwing at boot.
    //
    // `restoredRows > 0` is the test rather than "is this the first launch?",
    // because it asks the only question that matters: is there already data
    // here? A tenant that legitimately has zero rows is seeded, which is
    // correct — an empty library is indistinguishable from a new one, and
    // seeding it writes through to durable storage, so it happens exactly
    // once.
    //
    // ⭐ THE ACCOUNT DIRECTORY IS A SECOND, INDEPENDENT CONDITION.
    //
    // `persistedAccountCount` is checked as well as `restoredRows`, because
    // the two can legitimately disagree and the seeder must be blocked if
    // EITHER holds data. A directory that already contains accounts must never
    // be re-seeded: doing so would mint duplicate identities for numbers that
    // already have one, breaching the 1:1 account/identity invariant
    // (`SID-INV-1`), and would silently overwrite live roles with demo roles.
    //
    // The count is used rather than `accounts.isNotEmpty` on purpose: a
    // directory whose records all fail to decode has a count above zero but an
    // empty list. Seeding over it would destroy the damaged records — and the
    // only evidence of the damage — so a corrupt directory fails CLOSED
    // (sign-in unavailable, records preserved for recovery) rather than being
    // quietly replaced by demo data.
    final hasPersistedState = restoredRows > 0 || persistedAccountCount > 0;

    if (seeder != null && !hasPersistedState) {
      await seeder(container, accounts);

      // Persist the seeded directory, so the NEXT boot can resolve the
      // accounts a persisted session points at. Written after the seeder
      // rather than inside it: the seeder builds the account list, and
      // persistence is the composition root's concern, not its.
      //
      // This is what makes P1 session restore work end to end — without it a
      // restored session finds an empty directory and is correctly refused.
      accountStore.saveAll(accounts);
    }
    return container;
  }
}

/// `IMPL-414` — adapter for `BC-02`'s idempotency port.
///
/// `BC-02` declares [MembershipIdempotencyStore]; `platform/services` owns
/// the mechanism. Binding them here keeps `domain/library` off the
/// `platform/services` import edge, which `ADR-0012` currently waives only
/// because *"the interfaces are missing"*.
final class MembershipIdempotencyAdapter implements MembershipIdempotencyStore {
  const MembershipIdempotencyAdapter(this._service);
  final IdempotencyService _service;

  @override
  Membership? recall(IdempotencyKey key) => _service.recall<Membership>(key);

  @override
  void remember(IdempotencyKey key, Membership result) =>
      _service.remember(key, result);
}

/// `SM-3.6` / `ADR-0179` — adapter for BC-01's idempotency port, same shape
/// and same reason as [MembershipIdempotencyAdapter]: `enrollment` declares
/// the port; `platform/services` owns the mechanism; binding them is the
/// composition root's job.
final class EnrollmentIdempotencyAdapter implements EnrollmentIdempotencyStore {
  const EnrollmentIdempotencyAdapter(this._service);
  final IdempotencyService _service;

  @override
  StudentRecord? recall(IdempotencyKey key) =>
      _service.recall<StudentRecord>(key);

  @override
  void remember(IdempotencyKey key, StudentRecord result) =>
      _service.remember(key, result);
}

/// The outcome of a walk-in registration, as [AppContainer.registerWalkIn]
/// reports it. Sealed so a new outcome is a compile error at the desk, not a
/// silent fall-through. The app layer sees these types through the
/// composition root — never the `BC-01` aggregate behind them.
sealed class EnrollmentOutcome {
  const EnrollmentOutcome();
}

/// `SM-3.9` — the registration succeeded.
final class EnrolledOutcome extends EnrollmentOutcome {
  const EnrolledOutcome({
    required this.studentRecordId,
    required this.enrollmentNumber,
  });

  final StudentRecordId studentRecordId;
  final String enrollmentNumber;
}

/// `SM-3.13` — this person is already enrolled here. Carries the existing
/// record so the desk opens it instead of retrying.
final class DuplicateOutcome extends EnrollmentOutcome {
  const DuplicateOutcome({
    required this.existingStudentRecordId,
    required this.message,
  });

  final StudentRecordId existingStudentRecordId;
  final String message;
}

/// `SM-3.14` — the person has archived record(s). Carries the
/// most-recently-archived record (`SM-3.14a`) and the count, so the desk can
/// present restore — which only [RestoreStudent] (TR-1) may perform.
final class RestoreRequiredOutcome extends EnrollmentOutcome {
  const RestoreRequiredOutcome({
    required this.archivedStudentRecordId,
    required this.archivedCount,
    required this.message,
  });

  final StudentRecordId archivedStudentRecordId;
  final int archivedCount;
  final String message;
}

/// Any other business refusal — message is operator-facing (`ERR-1130`).
final class FailedOutcome extends EnrollmentOutcome {
  const FailedOutcome(this.message);
  final String message;
}

/// `IMPL-411` — the `E-01` anti-corruption layer.
///
/// `BC-02` declares [EnrollmentStatusReader]; `BC-01` owns the state. Neither
/// imports the other. The translation lives in the composition root, which is
/// the one place already permitted to know both contexts, so the edge stays a
/// port rather than becoming a compile-time dependency.
///
/// It is an ACL and not a pass-through: a `StudentRecord` carries name, phone
/// and address, all of which `MM-BR-021` forbids on `BC-02`'s side. Only the
/// enrollment state crosses, mapped value-by-value so that adding a fifth
/// state upstream is a compile error here instead of a silent admission.
final class StudentRecordEnrollmentAcl implements EnrollmentStatusReader {
  const StudentRecordEnrollmentAcl(this._students);
  final StudentRepository _students;

  @override
  MembershipEnrollmentState? stateFor(StudentRecordId id) {
    final record = _students.byId(id);
    if (record == null) return null;
    return switch (record.status) {
      EnrollmentStatus.active => MembershipEnrollmentState.active,
      EnrollmentStatus.inactive => MembershipEnrollmentState.inactive,
      EnrollmentStatus.suspended => MembershipEnrollmentState.suspended,
      EnrollmentStatus.archived => MembershipEnrollmentState.archived,
    };
  }
}

// ── App-facing read-port adapters (PRD-004 §3.4 wave 4) ─────────────
//
// `app` may not compile-time-import `domain/library` (manifest L628 — the
// nine `TASK-D10` boundary sites). These adapters bind the domain
// repositories and read services to the rank-0 port interfaces declared in
// `liboora_contracts`, so the UI consumes contract DTOs only. Each mapping is
// field-for-field against what a screen demonstrably renders — nothing is
// invented, and no analytics counter stands in for an entity.

/// `BC-01` → [StudentDirectoryPort].
final class StudentDirectoryAdapter implements StudentDirectoryPort {
  StudentDirectoryAdapter({
    required StudentRepository students,
    required MembershipRepository memberships,
    required OutstandingBalanceService outstanding,
    required Clock clock,
  }) : _students = students,
       _memberships = memberships,
       _outstanding = outstanding,
       _clock = clock;

  final StudentRepository _students;
  final MembershipRepository _memberships;
  final OutstandingBalanceService _outstanding;
  final Clock _clock;

  StudentEntry _entry(StudentRecord s) => StudentEntry(
    id: s.id,
    fullName: s.fullName,
    phone: s.phone,
    enrollmentNumber: s.enrollmentNumber,
  );

  @override
  List<StudentEntry> all() => [for (final s in _students.all()) _entry(s)];

  @override
  StudentPage page({String? cursor}) {
    final p = _students.paginatedList(cursor: cursor);
    return StudentPage(
      items: [for (final s in p.items) _entry(s)],
      nextCursor: p.nextCursor,
    );
  }

  @override
  StudentEntry? byId(StudentRecordId id) {
    final s = _students.byId(id);
    return s == null ? null : _entry(s);
  }

  @override
  List<StudentEntry> expiringSoon() {
    final today = _clock.today();
    return [
      for (final s in _students.all())
        if (_memberships
            .forStudent(s.id)
            .any((m) => m.expiringSoon(today, within: 7)))
          _entry(s),
    ];
  }

  @override
  List<StudentEntry> withOpenDues() => [
    for (final s in _students.all())
      if (_outstanding.hasOpenDues(s.id)) _entry(s),
  ];

  @override
  void verifyCursorTenant(String cursor) =>
      _students.verifyCursorTenant(cursor);
}

/// `BC-02` → [MembershipReadPort].
final class MembershipReadAdapter implements MembershipReadPort {
  MembershipReadAdapter({
    required MembershipValidityReader validity,
    required MembershipRepository memberships,
    required MembershipPlanRepository plans,
    required Clock clock,
  }) : _validity = validity,
       _memberships = memberships,
       _plans = plans,
       _clock = clock;

  final MembershipValidityReader _validity;
  final MembershipRepository _memberships;
  final MembershipPlanRepository _plans;
  final Clock _clock;

  @override
  ValidityView validityOf(StudentRecordId id) {
    final v = _validity.forStudent(id, _clock.today());
    return ValidityView(
      planName: v.planName,
      isValid: v.isValid,
      validUntil: v.validUntil,
      seatQuota: v.seatQuota,
    );
  }

  @override
  List<MembershipTermView> historyFor(StudentRecordId id) {
    final today = _clock.today();
    return [
      for (final m in _memberships.forStudent(id))
        MembershipTermView(
          // MM-FR-026: the plan name is looked up at read time; the price is
          // the membership's own immutable snapshot. The withdrawn-plan
          // fallback is preserved verbatim.
          planName: _plans.byId(m.planId)?.name ?? 'Plan withdrawn',
          term: m.term,
          endsOn: m.endDate,
          price: m.priceSnapshot,
          isActiveOn: m.isValidOn(today),
        ),
    ];
  }
}

/// `BC-05` → [FeeReadPort].
final class FeeReadAdapter implements FeeReadPort {
  FeeReadAdapter({
    required FeeLedgerRepository ledgers,
    required OutstandingBalanceService outstanding,
  }) : _ledgers = ledgers,
       _outstanding = outstanding;

  final FeeLedgerRepository _ledgers;
  final OutstandingBalanceService _outstanding;

  LedgerView _view(FeeLedger l) => LedgerView(
    totalDue: l.totalDue,
    totalReceived: l.totalReceived,
    dues: [
      for (final d in l.dues)
        DueView(
          description: d.description,
          dueOn: d.dueOn,
          discount: d.discount,
          netAmount: d.netAmount,
        ),
    ],
    receipts: [
      for (final r in l.receipts)
        ReceiptView(
          receiptNumber: r.receiptNumber,
          mode: r.mode,
          amount: r.amount,
          receivedOn: r.receivedOn,
          collectedBy: r.collectedBy,
        ),
    ],
  );

  @override
  LedgerView? ledgerFor(StudentRecordId id) {
    final l = _ledgers.forStudent(id);
    return l == null ? null : _view(l);
  }

  @override
  Money outstandingFor(StudentRecordId id) => _outstanding.forStudent(id);

  @override
  bool hasOpenDues(StudentRecordId id) => _outstanding.hasOpenDues(id);

  @override
  Money totalOutstanding() =>
      _ledgers.all().fold(Money.zero, (sum, l) => sum + l.balance);

  @override
  ({Money raised, Money received}) totals() {
    final all = _ledgers.all();
    return (
      raised: all.fold(Money.zero, (sum, l) => sum + l.totalDue),
      received: all.fold(Money.zero, (sum, l) => sum + l.totalReceived),
    );
  }

  @override
  List<ReceiptView> allReceipts() => [
    for (final l in _ledgers.all())
      for (final r in l.receipts)
        ReceiptView(
          receiptNumber: r.receiptNumber,
          mode: r.mode,
          amount: r.amount,
          receivedOn: r.receivedOn,
          collectedBy: r.collectedBy,
        ),
  ];
}

/// `BC-04` → [SeatingReadPort].
final class SeatingReadAdapter implements SeatingReadPort {
  const SeatingReadAdapter(this._seatMap);
  final SeatMapService _seatMap;

  @override
  List<SeatOccupancyView> currentMap(
    String Function(StudentRecordId id) nameOf,
  ) => [
    for (final o in _seatMap.currentMap(nameOf))
      SeatOccupancyView(
        seatId: o.seat.id,
        label: o.seat.label,
        zone: o.seat.zone,
        hasPowerSocket: o.seat.hasPowerSocket,
        isOccupied: o.isOccupied,
        studentName: o.studentName,
        allocationId: o.allocation?.id,
        allocatedUntil: o.allocation?.window.end,
      ),
  ];

  @override
  ({int total, int occupied, int free}) summary() => _seatMap.summary();
}

/// What [AppContainer.boot] needs from a seeder, expressed without naming one.
///
/// Declared here and implemented in `seed.dart`, so the dependency runs
/// upward-to-caller rather than forming the `di -> seed -> di` cycle that
/// law L1 forbids. See `MODULE_DEPENDENCY_MATRIX` §8.2.
typedef ContainerSeeder =
    Future<void> Function(AppContainer container, List<Account> accounts);
