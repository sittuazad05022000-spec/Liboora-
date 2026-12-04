/// **BC-05 Fee & Collection** — public barrel.
library;

export 'domain/fee_ledger.dart';
// PaymentMode lives in the shared kernel; re-exported so existing consumers
// of this barrel keep resolving it.
export 'package:liboora_contracts/liboora_contracts.dart' show PaymentMode;

import 'package:liboora_contracts/liboora_contracts.dart';

import '../../../platform/data/data.dart';
import '../../../platform/identity/identity.dart';
import '../../../platform/services/services.dart';
import 'domain/fee_ledger.dart';

abstract interface class FeeLedgerRepository {
  FeeLedger? forStudent(StudentRecordId id);
  FeeLedger openFor(StudentRecordId id);
  List<FeeLedger> all();
  void save(FeeLedger ledger);
}

final class InMemoryFeeLedgerRepository implements FeeLedgerRepository {
  InMemoryFeeLedgerRepository(this._store);
  final TenantPartitionedStore<FeeLedger> _store;

  @override
  FeeLedger? forStudent(StudentRecordId id) => _store.get(id.value);

  @override
  FeeLedger openFor(StudentRecordId id) {
    final existing = _store.get(id.value);
    if (existing != null) return existing;
    final ledger = FeeLedger(studentRecordId: id);
    _store.put(id.value, ledger);
    return ledger;
  }

  @override
  List<FeeLedger> all() => _store.all();

  @override
  void save(FeeLedger ledger) =>
      _store.put(ledger.studentRecordId.value, ledger);
}

/// Published read model consumed by Enrollment before archival (edge E-06)
/// and by the dashboards. Enrollment must NOT reach into the ledger itself.
final class OutstandingBalanceService {
  OutstandingBalanceService(this._repo);
  final FeeLedgerRepository _repo;

  Money forStudent(StudentRecordId id) =>
      _repo.forStudent(id)?.balance ?? Money.zero;

  bool hasOpenDues(StudentRecordId id) => forStudent(id).isPositive;
}

/// Use case: raise a fee against a student.
final class RaiseFeeDue {
  RaiseFeeDue({
    required this.repo,
    required this.events,
    required this.clock,
    required this.ids,
    required this.tenant,
    required this.pdp,
  });

  final FeeLedgerRepository repo;
  final EventPublisher events;
  final Clock clock;
  final IdGenerator ids;
  final TenantContext tenant;
  final PolicyDecisionPoint pdp;

  Future<FeeDue> call({
    required AccessRole actorRole,
    required StudentRecordId studentId,
    required String description,
    required Money amount,
    FeeCategory category = FeeCategory.membership,
    int dueInDays = 7,
    String? sourceRef,
  }) async {
    pdp.require(actorRole, Permission.collectFee);

    final today = clock.today();
    final ledger = repo.openFor(studentId);
    final due = FeeDue(
      id: ids.next('due'),
      description: description,
      amount: amount,
      raisedOn: today,
      dueOn: today.add(Duration(days: dueInDays)),
      category: category,
      sourceRef: sourceRef,
    );
    ledger.raiseDue(due);
    repo.save(ledger);

    events.enqueue([
      DomainEvent(
        eventId: ids.next('evt'),
        eventType: 'fee.FeeDueRaised',
        tenantId: tenant.tenantId,
        aggregateId: studentId.value,
        occurredAt: clock.now(),
        actorId: tenant.actorId,
        correlationId: tenant.correlationId,
        payload: {
          'studentRecordId': studentId.value,
          'dueId': due.id,
          'amountMinor': amount.minorUnits,
          'category': category.name,
          'dueOn': due.dueOn.toIso8601String(),
        },
      ),
    ]);
    await events.drain();
    return due;
  }
}

/// Use case: collect a payment.
///
/// Idempotent by construction. Charging a student twice because the network
/// hiccupped is the single most trust-destroying bug this product can ship,
/// so the guard sits before the aggregate, not in the UI.
///
/// **Audit rides the outbox (E-20).** This class deliberately holds no
/// [AuditSink]: the `fee.FeePaymentReceived` fact it publishes IS the audit
/// record's source, delivered by the bus subscription the composition root
/// wires. Calling audit synchronously here would order the governance write
/// *inside* this use case's transaction, which E-20 (Bounded Context Map)
/// forbids — audit observes committed facts, it does not participate in them.
final class CollectFee {
  CollectFee({
    required this.repo,
    required this.idempotency,
    required this.events,
    required this.clock,
    required this.ids,
    required this.tenant,
    required this.pdp,
  });

  final FeeLedgerRepository repo;
  final IdempotencyService idempotency;
  final EventPublisher events;
  final Clock clock;
  final IdGenerator ids;
  final TenantContext tenant;
  final PolicyDecisionPoint pdp;

  Future<({Receipt receipt, bool duplicate})> call({
    required AccessRole actorRole,
    required StudentRecordId studentId,
    required Money amount,
    PaymentMode mode = PaymentMode.cash,
    String? againstDueId,
    String? note,
    IdempotencyKey? key,
  }) async {
    pdp.require(actorRole, Permission.collectFee);

    final idem = key ?? IdempotencyKey(ids.next('pay'));
    final prior = idempotency.recall<Receipt>(idem);
    if (prior != null) return (receipt: prior, duplicate: true);

    final now = clock.now();
    final ledger = repo.openFor(studentId);

    final receipt = Receipt(
      id: ids.next('rcpt'),
      receiptNumber:
          'RCP-${now.year}-${(ledger.receipts.length + 1).toString().padLeft(4, '0')}',
      amount: amount,
      mode: mode,
      receivedOn: now,
      collectedBy: tenant.actorId ?? 'system',
      againstDueId: againstDueId,
      note: note,
    );

    ledger.recordReceipt(receipt);
    repo.save(ledger);
    idempotency.remember(idem, receipt);

    events.enqueue([
      DomainEvent(
        eventId: ids.next('evt'),
        eventType: 'fee.FeePaymentReceived',
        tenantId: tenant.tenantId,
        aggregateId: studentId.value,
        occurredAt: now,
        actorId: tenant.actorId,
        correlationId: tenant.correlationId,
        payload: {
          'studentRecordId': studentId.value,
          'receiptNumber': receipt.receiptNumber,
          'amountMinor': amount.minorUnits,
          'mode': mode.name,
          'balanceAfterMinor': ledger.balance.minorUnits,
        },
      ),
    ]);
    await events.drain();
    return (receipt: receipt, duplicate: false);
  }
}

/// `E-07` consumer — raises a FeeDue from membership lifecycle facts.
///
/// **Authority.** FROZEN `PRD-008` §11: *"A FeeDue MUST be raised on receipt
/// of `membership.MembershipCreated`, `MembershipRenewed`,
/// `MembershipUpgraded` or `MembershipFrozen` via E-07."* V1 implements the
/// Created and Renewed limbs: Upgraded is not publishable (`MM-GAP-007a` —
/// BC Map §9 omits the event), and Frozen is unreachable in V1
/// (`MM-FR-073`/`MM-XC-009`). This is a recorded scope decision, not an
/// omission.
///
/// The rules it executes, each by construction:
///  * `FEE-FR-007` — the due is raised on receipt of the fact, by the bus
///    subscription the composition root wires, never by the producer.
///  * `FEE-FR-008` — the due carries the student reference, the tenant it
///    belongs to (the store partitions it), the money as a `Money` snapshot,
///    and the originating event id as [FeeDue.sourceRef].
///  * `FEE-FR-009` — idempotent on the originating event id: a due whose
///    `sourceRef` equals a previously delivered event id is never raised
///    twice. The ledger itself is the durable record, so this survives a
///    redelivery after a restart, not merely an in-process replay.
///  * `FEE-FR-059` — the price is taken solely from the fact's own snapshot
///    (`priceMinor`); the plan catalogue is never consulted, so a later plan
///    edit cannot rewrite what was already sold.
///  * `FEE-BR-007` (v1.5) — the V1 due-date offset is zero days, so no
///    calendar arithmetic happens and `FEE-FR-014`'s HolidayCalendar
///    consultation (which would travel `E-06`) is not yet reachable.
///
/// **Why no [PolicyDecisionPoint].** This is not a staff action; it is the
/// mandated consequence of a committed fact, attributed to the fact's own
/// actor. A permission check here would refuse the system its own bookkeeping.
final class FeeDueFromMembershipFacts {
  FeeDueFromMembershipFacts({
    required this.repo,
    required this.events,
    required this.clock,
    required this.ids,
    required this.tenant,
  });

  final FeeLedgerRepository repo;
  final EventPublisher events;
  final Clock clock;
  final IdGenerator ids;
  final TenantContext tenant;

  /// `membership.MembershipCreated` → the first term's due.
  Future<void> onMembershipCreated(DomainEvent e) => _raise(e);

  /// `membership.MembershipRenewed` → the renewal term's due.
  Future<void> onMembershipRenewed(DomainEvent e) => _raise(e);

  Future<void> _raise(DomainEvent e) async {
    // Defensive, never inventive: a fact that does not name its student and
    // the price actually sold raises nothing. Inventing a due with a guessed
    // amount would be worse than missing one.
    final studentRaw = e.payload['studentRecordId'];
    final priceMinor = e.payload['priceMinor'];
    if (studentRaw is! String || studentRaw.isEmpty) return;
    if (priceMinor is! int) return;
    if (e.tenantId != tenant.tenantId) return;

    final studentId = StudentRecordId(studentRaw);
    final existing = repo.forStudent(studentId);

    // `FEE-FR-009` — durable idempotency on the originating event id.
    if (existing != null &&
        existing.dues.any((d) => d.sourceRef == e.eventId)) {
      return;
    }

    final today = clock.today();
    final planName = e.payload['planName'];
    final due = FeeDue(
      id: ids.next('due'),
      description: planName is String && planName.isNotEmpty
          ? planName
          : 'Membership',
      amount: Money.paise(priceMinor),
      raisedOn: today,
      // `FEE-BR-007` v1.5 — V1 offset is zero days, so due date == raise date.
      dueOn: today,
      category: FeeCategory.membership,
      sourceRef: e.eventId,
    );

    final ledger = existing ?? repo.openFor(studentId);
    ledger.raiseDue(due);
    repo.save(ledger);

    // Mirror RaiseFeeDue's published shape so every `fee.FeeDueRaised`
    // consumer sees one contract regardless of who raised it. Enqueued, not
    // drained: this consumer runs inside the bus's own drain loop, and the
    // outer loop delivers the staged fact before the loop ends. A re-entrant
    // drain here would recurse the delivery it is part of.
    events.enqueue([
      DomainEvent(
        eventId: ids.next('evt'),
        eventType: 'fee.FeeDueRaised',
        tenantId: tenant.tenantId,
        aggregateId: studentId.value,
        occurredAt: clock.now(),
        actorId: e.actorId,
        correlationId: tenant.correlationId,
        payload: {
          'studentRecordId': studentId.value,
          'dueId': due.id,
          'amountMinor': due.amount.minorUnits,
          'category': due.category.name,
          'dueOn': due.dueOn.toIso8601String(),
        },
      ),
    ]);
  }
}
