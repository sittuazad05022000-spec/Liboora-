/// Demo data seeder.
///
/// Deliberately drives the **real use cases** rather than stuffing the stores
/// directly. Consequences that matter:
///
///  * Every dashboard number is derived from published events, so the
///    projections are exercised on the very first frame.
///  * Every invariant is exercised too — if `Membership.assertNoOverlap` or
///    `SeatAllocation.assertSeatFree` were wrong, boot would throw.
///  * A second tenant is seeded so cross-tenant isolation is demonstrable,
///    not merely asserted in a document.
library;

import 'package:liboora_contracts/liboora_contracts.dart';

import '../domain/library/attendance/attendance.dart';
import '../domain/library/membership/membership.dart';
import '../domain/library/policy/policy.dart';
import '../domain/library/seating/seating.dart';
import '../domain/person/person.dart';
import '../domain/social/social.dart';
import '../platform/identity/identity.dart';
import '../platform/tenancy/tenancy.dart';
import '../platform/business/business.dart';
import 'di.dart';

/// The tenant the demo signs into.
const kDemoTenant = TenantId('tnt_aspirants');
const kDemoBranch = BranchId('brn_lajpat');
const kDemoBranchTwo = BranchId('brn_saket');

/// A second tenant, seeded to prove partitioning.
const kOtherTenant = TenantId('tnt_focuszone');
const kOtherBranch = BranchId('brn_kota');

Future<void> seedDemoData(AppContainer c, List<Account> accounts) async {
  _seedTenants(c);
  _seedAccounts(c, accounts);

  // ── Demo tenant ────────────────────────────────────────────────
  // MM-FR-007: plans are tenant/branch-scoped, so the catalogue is seeded
  // inside the scope it belongs to rather than once globally. Branches and
  // policies are tenant-partitioned too (the final audit closed the
  // cross-tenant leak), so they seed inside their own scope as well — a
  // partitioned store refuses to write without its tenant in scope.
  c.enterScope(tenant: kDemoTenant, branch: kDemoBranch, actor: 'seed');
  _seedBranches(c, tenant: kDemoTenant);
  _seedPolicies(c, tenant: kDemoTenant);
  _seedPlans(c, tenant: kDemoTenant, branch: kDemoBranch);
  _seedSeatLayout(c);
  await _seedStudents(c);
  c.leaveScope();

  // ── Second tenant, so isolation is visible ─────────────────────
  c.enterScope(tenant: kOtherTenant, branch: kOtherBranch, actor: 'seed');
  _seedBranches(c, tenant: kOtherTenant);
  _seedPolicies(c, tenant: kOtherTenant);
  _seedPlans(c, tenant: kOtherTenant, branch: kOtherBranch);
  _seedOtherTenantSeats(c);
  await _seedOtherTenantStudents(c);
  c.leaveScope();

  c.clock.unpin();
}

// ───────────────────────────────────────────────────────────────────
// Tenancy, policy, catalogue
// ───────────────────────────────────────────────────────────────────

void _seedTenants(AppContainer c) {
  c.tenants.addAll([
    const Tenant(
      id: kDemoTenant,
      name: 'Aspirants Study Hub',
      tier: TenantTier.growth,
    ),
    const Tenant(
      id: kOtherTenant,
      name: 'FocusZone Library',
      tier: TenantTier.starter,
    ),
  ]);

  c.entitlements.registerTenant(kDemoTenant, PlanTier.growth);
  c.entitlements.registerTenant(kOtherTenant, PlanTier.starter);
}

/// Branch display records, owned by **BC-06** rather than by `Tenant`.
///
/// These `BranchDisplay` records carry exactly the fields the previous
/// `Tenant.branches` list carried, so no screen changes what it shows. What
/// changed is *who owns them*: `IMPL-801` removed `Branch` from
/// `platform/tenancy` (defect `D-013-01`, `ADR-0050` §3.1), and Bounded
/// Context Map L210 puts branches in BC-06.
///
/// Seeded **per tenant, inside its scope** (final audit): branch ids are only
/// unique within a tenant, and a partitioned store refuses a tenant-less
/// write, so the pre-audit version — which wrote all three records into one
/// global map from no scope — is precisely the leak this closes.
///
/// ⛔ This seeds **display data only**. It enforces no `LIB-9.1` one-branch
/// rule and creates no `Floor` or `Zone` — `PRD-002` `LIB-9`…`LIB-11` remain
/// unimplemented. The two-branch demo tenant is seed data for the branch
/// switcher, ⛔ **not** a claim that multi-branch is supported (that is V3,
/// per Bounded Context Map L210 and open question `Q-02`).
void _seedBranches(AppContainer c, {required TenantId tenant}) {
  final records = tenant == kDemoTenant
      ? const [
          (
            kDemoBranch,
            'Lajpat Nagar',
            'Block C, Lajpat Nagar II, New Delhi',
          ),
          (kDemoBranchTwo, 'Saket', 'Press Enclave Road, Saket, New Delhi'),
        ]
      : const [(kOtherBranch, 'Kota Main', 'Talwandi, Kota, Rajasthan')];
  for (final (id, name, address) in records) {
    c.branches.save(BranchDisplay(id: id, name: name, address: address));
  }
}

void _seedPolicies(AppContainer c, {required TenantId tenant}) {
  final from = DateTime(DateTime.now().year, 1, 1);

  if (tenant == kOtherTenant) {
    c.policies.save(
      BranchPolicy(
        branchId: kOtherBranch,
        workingHours: const WorkingHours(
          opensAt: 5 * 60,
          closesAt: 24 * 60 - 1,
        ),
        effectiveFrom: from,
      ),
    );
    return;
  }

  // 06:00 – 23:00, the realistic window for an Indian study hall.
  c.policies.save(
    BranchPolicy(
      branchId: kDemoBranch,
      workingHours: const WorkingHours(opensAt: 6 * 60, closesAt: 23 * 60),
      effectiveFrom: from,
      graceMinutes: 30,
    ),
  );
  c.policies.save(
    BranchPolicy(
      branchId: kDemoBranchTwo,
      workingHours: const WorkingHours(opensAt: 7 * 60, closesAt: 22 * 60),
      effectiveFrom: from,
    ),
  );
}

/// Plan ids, so the roster names a plan instead of indexing a list.
const kPlanFloating = 'plan_float';
const kPlanReserved = 'plan_reserved';
const kPlanQuarterly = 'plan_quarter';
const kPlanAcCabin = 'plan_ac';

void _seedPlans(
  AppContainer c, {
  required TenantId tenant,
  required BranchId branch,
}) {
  final createdAt = c.clock.now();
  // Ids are namespaced by tenant because the catalogue is per tenant
  // (MM-FR-007) and two tenants may both sell a "Reserved Seat Monthly".
  String planId(String base) => '${base}_${tenant.value}';

  for (final p in <MembershipPlan>[
    MembershipPlan.create(
      id: planId(kPlanFloating),
      tenantId: tenant,
      branchId: branch,
      name: 'Floating Monthly',
      durationDays: 30,
      price: Money.rupees(1200),
      createdAt: createdAt,
      createdBy: 'seed',
      seatQuota: 0, // no reserved chair — first come, first served
    ),
    MembershipPlan.create(
      id: planId(kPlanReserved),
      tenantId: tenant,
      branchId: branch,
      name: 'Reserved Seat Monthly',
      durationDays: 30,
      price: Money.rupees(1800),
      createdAt: createdAt,
      createdBy: 'seed',
      seatQuota: 1,
    ),
    MembershipPlan.create(
      id: planId(kPlanQuarterly),
      tenantId: tenant,
      branchId: branch,
      name: 'Reserved Quarterly',
      durationDays: 90,
      price: Money.rupees(4800),
      createdAt: createdAt,
      createdBy: 'seed',
      seatQuota: 1,
    ),
    MembershipPlan.create(
      id: planId(kPlanAcCabin),
      tenantId: tenant,
      branchId: branch,
      name: 'AC Cabin Monthly',
      durationDays: 30,
      price: Money.rupees(2500),
      createdAt: createdAt,
      createdBy: 'seed',
      seatQuota: 1,
    ),
  ]) {
    c.membershipPlans.save(p);
  }
}

/// The plan a seeded student is sold, resolved by id within the scope.
MembershipPlan _planFor(AppContainer c, TenantId tenant, String base) {
  final id = '${base}_${tenant.value}';
  final plan = c.membershipPlans.byId(id);
  if (plan == null) {
    throw StateError('Seed error: plan $id was not seeded for $tenant.');
  }
  return plan;
}

/// Seeds the demo accounts.
///
/// Every account is created WITH its Global Person Identity, minted through the
/// real [PersonIdentityService] rather than hardcoded. That is deliberate: it
/// exercises the `1:1` invariant (`SID-INV-1`) and the atomic-creation rule
/// (`SID-4.11`) at boot, so a regression in either fails loudly here instead of
/// silently in production.
void _seedAccounts(AppContainer c, List<Account> accounts) {
  // Derived from the constant, never duplicated: a second copy of the tenant
  // id string would drift the first time one of them changed.
  final demo = kDemoTenant.value;

  // Mints the identity for a seeded account exactly as BC-18 does in
  // production. There is deliberately no path here that builds an Account
  // without one.
  PersonId identityFor(String accountId, String displayName) => c
      .identityService
      .createFor(account: AccountId(accountId), displayName: displayName);

  accounts.addAll([
    Account(
      id: const AccountId('acc_owner'),
      personId: identityFor('acc_owner', 'Rajesh Sharma'),
      phone: '9810000001',
      displayName: 'Rajesh Sharma',
      roles: {
        demo: {AccessRole.owner},
      },
    ),
    Account(
      id: const AccountId('acc_manager'),
      personId: identityFor('acc_manager', 'Priya Nair'),
      phone: '9810000002',
      displayName: 'Priya Nair',
      roles: {
        demo: {AccessRole.manager},
      },
    ),
    Account(
      id: const AccountId('acc_reception'),
      personId: identityFor('acc_reception', 'Amit Kumar'),
      phone: '9810000003',
      displayName: 'Amit Kumar',
      roles: {
        demo: {AccessRole.reception},
      },
    ),
    Account(
      id: const AccountId('acc_student'),
      phone: '9810000004',
      displayName: 'Sneha Verma',
      personId: identityFor('acc_student', 'Sneha Verma'),
      roles: {
        demo: {AccessRole.student},
      },
    ),
    Account(
      id: const AccountId('acc_parent'),
      personId: identityFor('acc_parent', 'Suresh Verma'),
      phone: '9810000005',
      displayName: 'Suresh Verma',
      roles: {
        demo: {AccessRole.parent},
      },
    ),
  ]);

  // Profile detail belongs to the identity (BC-10), which already exists for
  // every account above. Enriching it is an update, never a second creation.
  final sneha = c.identities.byAccountId(const AccountId('acc_student'));
  if (sneha == null) {
    // Unreachable: the account was just created with its identity. Asserted
    // rather than assumed, per SID-4.56.
    throw StateError('Seeded account has no Global Person Identity.');
  }
  sneha
    ..headline = 'B.Com final year · targeting CAT 2026'
    ..examTrack = 'CAT';

  // BC-11 presence is a separate, cross-tenant projection keyed on PersonId.
  // It stores no name and no headline — those are resolved from BC-10, never
  // copied (SID-BR-11, SID-4.53). Nothing in the library domain reads this.
  c.socialPresences.save(
    SocialPresence(personId: sneha.personId)..lifetimeStudyMinutes = 41 * 60,
  );
}

// ───────────────────────────────────────────────────────────────────
// Seats
// ───────────────────────────────────────────────────────────────────

void _seedSeatLayout(AppContainer c) {
  final seats = <Seat>[];
  for (var i = 1; i <= 14; i++) {
    seats.add(
      Seat(
        id: 'A$i',
        label: 'A-${i.toString().padLeft(2, '0')}',
        zone: 'Silent Zone',
        hasPowerSocket: i % 2 == 0,
        isCorner: i == 1 || i == 14,
      ),
    );
  }
  for (var i = 1; i <= 8; i++) {
    seats.add(
      Seat(
        id: 'B$i',
        label: 'B-${i.toString().padLeft(2, '0')}',
        zone: 'AC Hall',
        hasPowerSocket: true,
      ),
    );
  }
  for (var i = 1; i <= 6; i++) {
    seats.add(
      Seat(
        id: 'C$i',
        label: 'C-${i.toString().padLeft(2, '0')}',
        zone: 'Discussion Zone',
      ),
    );
  }
  c.seatLayouts.save(SeatLayout(branchId: kDemoBranch, seats: seats));
}

void _seedOtherTenantSeats(AppContainer c) {
  c.seatLayouts.save(
    SeatLayout(
      branchId: kOtherBranch,
      seats: [
        for (var i = 1; i <= 10; i++)
          Seat(
            id: 'K$i',
            label: 'K-${i.toString().padLeft(2, '0')}',
            zone: 'Main Hall',
          ),
      ],
    ),
  );
}

// ───────────────────────────────────────────────────────────────────
// Students, memberships, seats, fees, attendance
// ───────────────────────────────────────────────────────────────────

/// (name, phone, birth year, plan index, seat id or null, paid in full)
const _roster =
    <
      ({
        String name,
        String phone,
        int birthYear,
        String plan,
        String? seat,
        bool paidInFull,
      })
    >[
      (
        name: 'Sneha Verma',
        phone: '9810000004',
        birthYear: 2003,
        plan: kPlanQuarterly,
        seat: 'A3',
        paidInFull: true,
      ),
      (
        name: 'Arjun Mehta',
        phone: '9810000011',
        birthYear: 2001,
        plan: kPlanReserved,
        seat: 'A5',
        paidInFull: true,
      ),
      (
        name: 'Kavya Iyer',
        phone: '9810000012',
        birthYear: 2002,
        plan: kPlanAcCabin,
        seat: 'B2',
        paidInFull: false,
      ),
      (
        name: 'Rohan Gupta',
        phone: '9810000013',
        birthYear: 2000,
        plan: kPlanFloating,
        seat: null,
        paidInFull: true,
      ),
      (
        name: 'Ananya Singh',
        phone: '9810000014',
        birthYear: 2004,
        plan: kPlanReserved,
        seat: 'A8',
        paidInFull: false,
      ),
      (
        name: 'Vikram Reddy',
        phone: '9810000015',
        birthYear: 1999,
        plan: kPlanReserved,
        seat: 'B5',
        paidInFull: true,
      ),
      (
        name: 'Meera Joshi',
        phone: '9810000016',
        birthYear: 2003,
        plan: kPlanFloating,
        seat: null,
        paidInFull: false,
      ),
      (
        name: 'Karan Malhotra',
        phone: '9810000017',
        birthYear: 2002,
        plan: kPlanQuarterly,
        seat: 'A11',
        paidInFull: true,
      ),
      (
        name: 'Divya Menon',
        phone: '9810000018',
        birthYear: 2001,
        plan: kPlanAcCabin,
        seat: 'B7',
        paidInFull: true,
      ),
      (
        name: 'Siddharth Rao',
        phone: '9810000019',
        birthYear: 2005,
        plan: kPlanReserved,
        seat: 'A14',
        paidInFull: false,
      ),
      (
        name: 'Ishita Bansal',
        phone: '9810000020',
        birthYear: 2000,
        plan: kPlanFloating,
        seat: null,
        paidInFull: true,
      ),
      (
        name: 'Nikhil Chawla',
        phone: '9810000021',
        birthYear: 2002,
        plan: kPlanReserved,
        seat: 'C2',
        paidInFull: false,
      ),
    ];

Future<void> _seedStudents(AppContainer c) async {
  const owner = AccessRole.owner;
  final records = <StudentRecordId>[];

  for (final r in _roster) {
    c.clock.pin(c.clock.todayAt(9, 0));

    // MP-GBR-01 / MP-GBR-02: every student has an account, and every account
    // has exactly one identity. The seeder mints both through the real service
    // so the enrollment below receives a PersonId it did not invent.
    final personId = c.identityService.createFor(
      account: AccountId('acc_${r.phone}'),
      displayName: r.name,
    );
    // `ADR-0179` — the DOB belongs to BC-10. Demo data enters through BC-10's
    // own write path so enrollment derives minor status from the identity
    // (`SM-4.5`), never from a StudentRecord field.
    c.identityService.recordDateOfBirth(
      personId: personId,
      dateOfBirth: DateTime(r.birthYear, 6, 15),
      recordedBy: 'seed',
    );

    final student = await c.enrollStudent(
      actorRole: owner,
      idempotencyKey: IdempotencyKey('seed_enroll_${r.phone}'),
      accountId: AccountId('acc_${r.phone}'),
      fullName: r.name,
      phone: r.phone,
      personId: personId,
      guardian: DateTime.now().year - r.birthYear < 18
          ? GuardianLink(
              name: 'Guardian of ${r.name}',
              phone: '98100999${records.length}',
            )
          : null,
    );
    records.add(student.id);
    c.linkStudentAccount(r.phone, student.id);

    final plan = _planFor(c, kDemoTenant, r.plan);

    // Membership starts staggered in the past so the dashboard shows a mix of
    // "expiring soon" and "comfortable".
    //
    // MM-FR-038 bounds a back-dated startDate by MM-CFG-003, and the seeder is
    // a caller like any other -- it gets no exemption. The stagger is
    // therefore taken modulo the configured window and read from the config
    // port rather than hard-coded, so retuning MM-CFG-003 cannot silently
    // break the seeder again. A shorter spread than the original 3..23 days,
    // which is a cosmetic loss in demo data and the correct trade against
    // weakening a frozen rule.
    final backdateWindow = c.membershipConfig.maxBackdateDays;
    final startedDaysAgo = records.length * 2 % (backdateWindow + 1);
    // MM-FR-041: the initial status turns on whether a payment *outcome* has
    // been received -- not on whether the ledger is settled. MM-FR-043 keys
    // activation on `fee.FeePaymentReceived`, and every roster row below
    // collects a payment (full, or a 50% part payment). So the outcome exists
    // for all of them and `true` is the honest answer here. `r.paidInFull`
    // describes the resulting balance, which is a BC-05 concern, not BC-02's.
    await c.createMembership(
      actorRole: owner,
      // MM-FR-047: a real caller supplies this. The seeder derives a stable
      // key per student so a re-run cannot double-sell.
      idempotencyKey: IdempotencyKey('seed_mem_${student.id.value}'),
      studentId: student.id,
      plan: plan,
      startingOn: c.clock.today().subtract(Duration(days: startedDaysAgo)),
      paymentAlreadyReceived: true,
    );

    // `E-07` — the due is raised by the fee consumer on receipt of
    // membership.MembershipCreated (FROZEN PRD-008 §11), priced from the
    // fact's own snapshot. The seeder drives no RaiseFeeDue here: raising
    // one explicitly would double-bill the event-mandated due.
    if (r.paidInFull) {
      await c.collectFee(
        actorRole: owner,
        studentId: student.id,
        amount: plan.price,
        // IDV-010 / ADR-0130: V1 is cash-only — no UPI, card or bank
        // rails exist to record a payment against.
        mode: PaymentMode.cash,
      );
    } else {
      await c.collectFee(
        actorRole: owner,
        studentId: student.id,
        amount: plan.price.prorate(50, 100),
        mode: PaymentMode.cash,
        note: 'Part payment',
      );
    }

    // Seat, where the plan includes one.
    if (r.seat != null) {
      await c.assignSeat(
        actorRole: owner,
        studentId: student.id,
        seatId: r.seat!,
      );
    }
  }

  await _seedTodaysAttendance(c, records);
}

/// A believable day: some early birds already checked out, most still inside.
Future<void> _seedTodaysAttendance(
  AppContainer c,
  List<StudentRecordId> records,
) async {
  const times = <(int, int)>[
    (6, 10),
    (6, 25),
    (7, 5),
    (7, 40),
    (8, 15),
    (8, 50),
    (9, 30),
    (10, 5),
    (10, 45),
    (11, 20),
  ];

  for (var i = 0; i < times.length && i < records.length; i++) {
    final (h, m) = times[i];
    c.clock.pin(c.clock.todayAt(h, m));
    await c.checkIn(
      actorRole: AccessRole.reception,
      studentId: records[i],
      // ATT-FR-008: V1 attendance is desk-verified; scanning is not
      // implemented (ADRs 0024/0025/0028 PROPOSED).
      method: VerificationMethod.manual,
    );
  }

  // First three have gone home for lunch.
  for (var i = 0; i < 3; i++) {
    c.clock.pin(c.clock.todayAt(13, 30 + i * 5));
    await c.checkOut(actorRole: AccessRole.reception, studentId: records[i]);
  }

  // Idempotency demonstration: the same key replayed is a no-op, not a
  // second punch. This is what an offline queue flush looks like.
  c.clock.pin(c.clock.todayAt(11, 21));
  const replayKey = IdempotencyKey('idem_offline_replay_demo');
  await c.checkIn(
    actorRole: AccessRole.reception,
    studentId: records[10],
    key: replayKey,
  );
  await c.checkIn(
    actorRole: AccessRole.reception,
    studentId: records[10],
    key: replayKey,
  );

  c.clock.unpin();
}

Future<void> _seedOtherTenantStudents(AppContainer c) async {
  c.clock.pin(c.clock.todayAt(9, 0));
  for (final name in ['Aditya Nair', 'Pooja Sharma', 'Harsh Tiwari']) {
    final phone = '9990000${c.students.all().length + 1}';
    final personId = c.identityService.createFor(
      account: AccountId('acc_$phone'),
      displayName: name,
    );
    // `ADR-0179` — DOB recorded through BC-10's write path (demo data, adult).
    c.identityService.recordDateOfBirth(
      personId: personId,
      dateOfBirth: DateTime(2002, 3, 10),
      recordedBy: 'seed',
    );
    final s = await c.enrollStudent(
      actorRole: AccessRole.owner,
      idempotencyKey: IdempotencyKey('seed_enroll_$phone'),
      accountId: AccountId('acc_$phone'),
      fullName: name,
      phone: phone,
      personId: personId,
    );
    await c.createMembership(
      actorRole: AccessRole.owner,
      idempotencyKey: IdempotencyKey('seed_mem_${s.id.value}'),
      studentId: s.id,
      plan: _planFor(c, kOtherTenant, kPlanReserved),
      startingOn: c.clock.today(),
      paymentAlreadyReceived: true,
    );
  }
  c.clock.unpin();
}
