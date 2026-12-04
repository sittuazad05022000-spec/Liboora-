/// **`E-07` / `FEE-FR-007` — membership facts raise fee dues.**
///
/// Authority: FROZEN `PRD-008` §11 — *"A FeeDue MUST be raised on receipt of
/// `membership.MembershipCreated`, `MembershipRenewed`,
/// `MembershipUpgraded` or `MembershipFrozen` via E-07."* V1 implements the
/// Created and Renewed limbs (Upgraded is not publishable — `MM-GAP-007a`;
/// Frozen is unreachable in V1 — `MM-FR-073`/`MM-XC-009`).
///
/// The rules pinned here, each with its own test:
///  * `FEE-FR-059` — the price comes solely from the fact's own snapshot.
///  * `FEE-FR-008` — the due carries the originating event id as `sourceRef`.
///  * `FEE-FR-009` — idempotent on the originating event id, so a
///    redelivery can never double-bill.
///  * `FEE-BR-007` (v1.5) — V1 due-date offset is zero.
///  * End-to-end through the real boot wiring: `CreateMembership` alone
///    produces exactly one due — the seeder drives no `RaiseFeeDue`, which
///    would double-bill the event-mandated one.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:liboora/bootstrap/clock.dart';
import 'package:liboora/bootstrap/di.dart';
import 'package:liboora/domain/library/fee/fee.dart';
import 'package:liboora/domain/library/membership/membership.dart';
import 'package:liboora/platform/business/business.dart';
import 'package:liboora/platform/data/data.dart';
import 'package:liboora/platform/event/event.dart';
import 'package:liboora/platform/identity/identity.dart';
import 'package:liboora/platform/observability/observability.dart';
import 'package:liboora/platform/tenancy/tenancy.dart';
import 'package:liboora_contracts/liboora_contracts.dart';

void main() {
  group('FeeDueFromMembershipFacts — the consumer contract', () {
    late MutableTenantContext ctx;
    late InMemoryFeeLedgerRepository repo;
    late EventBus events;
    late FeeDueFromMembershipFacts consumer;
    late MutableClock clock;
    late SequentialIdGenerator ids;
    const tenant = TenantId('tnt_e07');

    setUp(() {
      ctx = MutableTenantContext();
      ctx.enter(
        tenant: tenant,
        branch: const BranchId('brn_e07'),
        actor: 'tester',
        correlationId: 'e07-test',
      );
      repo = InMemoryFeeLedgerRepository(
        TenantPartitionedStore<FeeLedger>(ctx),
      );
      clock = MutableClock();
      ids = SequentialIdGenerator();
      events = EventBus(ConsoleTelemetry(ctx));
      consumer = FeeDueFromMembershipFacts(
        repo: repo,
        events: events,
        clock: clock,
        ids: ids,
        tenant: ctx,
      );
    });

    DomainEvent createdEvent({String eventId = 'evt_created_1'}) => DomainEvent(
      eventId: eventId,
      eventType: 'membership.MembershipCreated',
      tenantId: tenant,
      aggregateId: 'mem_1',
      occurredAt: DateTime(2026, 12, 1, 9),
      actorId: 'acc_owner',
      correlationId: 'corr_1',
      payload: {
        'membershipId': 'mem_1',
        'studentRecordId': 'SR-1',
        'planId': 'plan_float',
        'planName': 'Floating Monthly',
        'priceMinor': 120000,
        'currency': 'INR',
      },
    );

    test(
      'MembershipCreated raises one FeeDue at the fact\'s own snapshot',
      () async {
        await consumer.onMembershipCreated(createdEvent());

        final ledger = repo.forStudent(const StudentRecordId('SR-1'));
        expect(ledger, isNotNull);
        expect(ledger!.dues, hasLength(1));
        final due = ledger.dues.single;
        // `FEE-FR-059` — priced solely from the fact's snapshot.
        expect(due.amount, Money.rupees(1200));
        expect(due.category, FeeCategory.membership);
        expect(due.description, 'Floating Monthly');
        // `FEE-FR-008` — the originating event reference.
        expect(due.sourceRef, 'evt_created_1');
        // `FEE-BR-007` v1.5 — V1 due-date offset is zero.
        expect(due.dueOn, due.raisedOn);
      },
    );

    test('MembershipRenewed raises a due the same way', () async {
      await consumer.onMembershipCreated(
        createdEvent(eventId: 'evt_created_1'),
      );
      await consumer.onMembershipRenewed(
        DomainEvent(
          eventId: 'evt_renewed_1',
          eventType: 'membership.MembershipRenewed',
          tenantId: tenant,
          aggregateId: 'mem_1',
          occurredAt: DateTime(2026, 12, 31, 9),
          actorId: 'acc_owner',
          correlationId: 'corr_2',
          payload: {
            'membershipId': 'mem_2',
            'studentRecordId': 'SR-1',
            'planId': 'plan_float',
            'planName': 'Floating Monthly',
            'priceMinor': 120000,
            'currency': 'INR',
          },
        ),
      );

      final dues = repo.forStudent(const StudentRecordId('SR-1'))!.dues;
      expect(dues, hasLength(2));
      expect(dues.last.sourceRef, 'evt_renewed_1');
    });

    test('a redelivered event never double-bills (FEE-FR-009)', () async {
      final e = createdEvent();
      await consumer.onMembershipCreated(e);
      await consumer.onMembershipCreated(e);

      expect(
        repo.forStudent(const StudentRecordId('SR-1'))!.dues,
        hasLength(1),
        reason:
            'FEE-FR-009: idempotent on the originating event id. Charging a '
            'member twice for one term is the trust-destroying failure mode.',
      );
    });

    test('a fact that names no student or price raises nothing', () async {
      // Never inventive: a payload missing the student reference or the
      // price snapshot cannot produce a due with a guessed amount.
      await consumer.onMembershipCreated(
        DomainEvent(
          eventId: 'evt_bad_1',
          eventType: 'membership.MembershipCreated',
          tenantId: tenant,
          aggregateId: 'mem_9',
          occurredAt: DateTime(2026, 12, 1, 9),
          actorId: 'acc_owner',
          correlationId: 'corr_9',
          payload: {
            'membershipId': 'mem_9',
            'planId': 'plan_float',
            'planName': 'Floating Monthly',
          },
        ),
      );
      expect(repo.all(), isEmpty);
    });

    test('a fact from another tenant raises nothing here', () async {
      // The ledger store partitions by tenant; a fact that belongs to a
      // different library must not mint a due in this one.
      await consumer.onMembershipCreated(
        DomainEvent(
          eventId: 'evt_other_1',
          eventType: 'membership.MembershipCreated',
          tenantId: const TenantId('tnt_OTHER'),
          aggregateId: 'mem_x',
          occurredAt: DateTime(2026, 12, 1, 9),
          actorId: 'acc_owner',
          correlationId: 'corr_x',
          payload: {
            'membershipId': 'mem_x',
            'studentRecordId': 'SR-X',
            'planName': 'Floating Monthly',
            'priceMinor': 120000,
          },
        ),
      );
      expect(repo.all(), isEmpty);
    });

    test('the consumer publishes one fee.FeeDueRaised per raise', () async {
      await consumer.onMembershipCreated(createdEvent());
      // EventBus only appends to its public log during drain(); the consumer
      // enqueues, so drain to observe the published fact.
      await events.drain();

      final feeFacts = events.log
          .where((e) => e.eventType == 'fee.FeeDueRaised')
          .toList();
      expect(feeFacts, hasLength(1));
      expect(feeFacts.single.payload['dueId'], isNotNull);
      expect(feeFacts.single.payload['amountMinor'], 120000);
      expect(feeFacts.single.aggregateId, 'SR-1');
    });
  });

  group('E-07 end-to-end through the real boot wiring', () {
    test(
      'CreateMembership alone produces exactly one event-mandated due',
      () async {
        final c = await AppContainer.boot();
        const tenant = TenantId('tnt_e07_e2e');
        c.enterScope(
          tenant: tenant,
          branch: const BranchId('brn_e07_e2e'),
          actor: 'tester',
        );
        c.entitlements.registerTenant(tenant, PlanTier.starter);

        final (personId, accountId) = c.provisionIdentityForEnrollment(
          phone: '9000000777',
          displayName: 'E07 Student',
          dateOfBirth: DateTime(2000, 1, 1),
        );
        final student = await c.enrollStudent(
          actorRole: AccessRole.owner,
          idempotencyKey: IdempotencyKey('e07_enroll_1'),
          accountId: accountId,
          fullName: 'E07 Student',
          phone: '9000000777',
          personId: personId,
        );

        final plan = MembershipPlan(
          id: 'plan_e07_e2e',
          tenantId: tenant,
          branchId: const BranchId('brn_e07_e2e'),
          name: 'Monthly Study',
          durationDays: 30,
          price: Money.rupees(1500),
          createdAt: c.clock.now(),
          createdBy: 'tester',
          seatQuota: 1,
        );
        c.membershipPlans.save(plan);

        await c.createMembership(
          actorRole: AccessRole.owner,
          idempotencyKey: IdempotencyKey('e07_mem_1'),
          studentId: student.id,
          plan: plan,
          paymentAlreadyReceived: false,
        );

        // Exactly ONE due — raised by the E-07 consumer on receipt of
        // membership.MembershipCreated, priced from the fact's snapshot. The
        // seeder drives no RaiseFeeDue (that would double-bill this one).
        final ledger = c.ledgers.forStudent(student.id);
        expect(ledger, isNotNull);
        expect(ledger!.dues, hasLength(1));
        expect(ledger.dues.single.amount, Money.rupees(1500));
        expect(ledger.dues.single.category, FeeCategory.membership);
        expect(ledger.dues.single.sourceRef, isNotNull);
      },
    );
  });
}
