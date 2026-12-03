/// `BC-24` Audit Trail — the D-016-01 / D-016-02 repair contract (PRD-016).
///
/// Pins the acceptance criteria the repairs are built against, verbatim from
/// FROZEN `PRD-016` §7/§8:
///
///   * `AUD-AC-007` — a cross-tenant query is an error, not an empty result.
///   * `AUD-AC-008` — a query with no resolved tenant context throws.
///   * `AUD-AC-009` — no method returns a value derived from more than one
///     tenant's entries, counts and "recent" listings included.
///   * `AUD-AC-010` — the same `eventId` delivered twice produces one entry.
///   * `AUD-AC-011` — every entry carries the ten envelope fields of
///     BC Map §9.1 L449–450.
///   * `AUD-AC-012` — the authoritative time is server-supplied; the old
///     epoch-zero default is gone; a producer-asserted moment survives only
///     as a distinct, non-authoritative payload field.
///
/// ⛔ `AUD-AC-013` (outbox atomicity, `D-016-03`) is NOT proven here — the
/// durable-outbox repair needs backend implementation authority this
/// scaffold does not hold. Per SID-4.56 it stays unmet, not silently claimed.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:liboora/platform/audit/audit.dart';
import 'package:liboora_contracts/liboora_contracts.dart';

final class _SeqIds implements IdGenerator {
  int _n = 0;
  @override
  String next([String prefix = 'id']) => '${prefix}_${++_n}';
}

final class _Ctx implements TenantContext {
  _Ctx(this._t);
  TenantId? _t;
  void enter(TenantId t) => _t = t;
  void leave() => _t = null;

  @override
  TenantId get tenantId {
    final t = _t;
    if (t == null) throw const TenantContextMissing();
    return t;
  }

  @override
  BranchId get branchId => BranchId('brn');
  @override
  String? get actorId => 'owner_1';
  @override
  bool get hasTenant => _t != null;
  @override
  String get correlationId => 'corr';
}

final DateTime _serverNow = DateTime(2026, 12, 3, 9, 0);

AuditTrail _trail({_Ctx? ctx}) => AuditTrail(
  idGen: _SeqIds(),
  clock: FixedClock(_serverNow),
  tenantContext: ctx ?? _Ctx(const TenantId('tnt_a')),
);

void main() {
  group('AUD-AC-010 · recording is idempotent on eventId', () {
    test('the same eventId delivered twice produces exactly one entry', () {
      final audit = _trail();
      final t = const TenantId('tnt_a');
      audit.append(
        tenantId: t,
        actor: 'system',
        action: 'fee.collect',
        target: 'stu_1',
        eventId: 'evt_same',
      );
      audit.append(
        tenantId: t,
        actor: 'system',
        action: 'fee.collect',
        target: 'stu_1',
        eventId: 'evt_same',
      );
      expect(audit.count, 1);
    });

    test('a redelivered domain fact produces one entry', () {
      final audit = _trail();
      final event = DomainEvent(
        eventId: 'evt_1',
        eventType: 'membership.MembershipCreated',
        tenantId: const TenantId('tnt_a'),
        aggregateId: 'mem_1',
        occurredAt: DateTime(2026, 12, 1, 8, 0),
        payload: const {'membershipId': 'mem_1'},
      );
      audit.recordDomainFact(event);
      audit.recordDomainFact(event); // at-least-once redelivery
      expect(audit.count, 1);
    });

    test('distinct eventIds are distinct entries', () {
      final audit = _trail();
      final t = const TenantId('tnt_a');
      audit.append(
        tenantId: t,
        actor: 'system',
        action: 'fee.collect',
        target: 'stu_1',
        eventId: 'evt_a',
      );
      audit.append(
        tenantId: t,
        actor: 'system',
        action: 'fee.collect',
        target: 'stu_2',
        eventId: 'evt_b',
      );
      expect(audit.count, 2);
    });
  });

  group('AUD-AC-011 · every entry carries the §9.1 envelope', () {
    test('a recorded domain fact carries all ten fields', () {
      final audit = _trail();
      audit.recordDomainFact(
        DomainEvent(
          eventId: 'evt_1',
          eventType: 'membership.MembershipCreated',
          tenantId: const TenantId('tnt_a'),
          aggregateId: 'mem_1',
          occurredAt: DateTime(2026, 12, 1, 8, 0),
          actorId: 'owner_1',
          correlationId: 'corr_user_action',
          causationId: 'evt_0',
          schemaVersion: 2,
          payload: const {'membershipId': 'mem_1', 'status': 'active'},
        ),
      );
      final e = audit.forTenant(const TenantId('tnt_a')).single;
      expect(e.eventId, 'evt_1');
      expect(e.action, 'membership.MembershipCreated'); // eventType
      expect(e.schemaVersion, 2);
      expect(e.tenantId, const TenantId('tnt_a')); // non-null
      expect(e.actor, 'owner_1'); // actorId
      expect(e.correlationId, 'corr_user_action');
      expect(e.causationId, 'evt_0');
      expect(e.aggregateId, 'mem_1');
      expect(e.detail['membershipId'], 'mem_1'); // payload
      expect(e.at, isA<DateTime>()); // occurredAt — authority checked below
    });
  });

  group('AUD-AC-012 · the recorded time is server time', () {
    test('the authoritative moment comes from the trail clock, never epoch 0',
        () {
      final audit = _trail();
      audit.append(
        tenantId: const TenantId('tnt_a'),
        actor: 'system',
        action: 'fee.collect',
        target: 'stu_1',
      );
      expect(
        audit.forTenant(const TenantId('tnt_a')).single.at,
        _serverNow,
        reason: 'D-016-02: an absent time previously recorded epoch zero; '
            'the trail now stamps server time itself',
      );
    });

    test('a producer-asserted moment survives only as a non-authoritative '
        'payload field', () {
      final audit = _trail();
      final producerMoment = DateTime(2026, 12, 1, 8, 0);
      audit.recordDomainFact(
        DomainEvent(
          eventId: 'evt_1',
          eventType: 'membership.MembershipRenewed',
          tenantId: const TenantId('tnt_a'),
          aggregateId: 'mem_1',
          occurredAt: producerMoment,
          payload: const {'membershipId': 'mem_1'},
        ),
      );
      final e = audit.forTenant(const TenantId('tnt_a')).single;
      expect(e.at, _serverNow, reason: 'server time is authoritative');
      expect(e.detail['sourceOccurredAt'], producerMoment.toIso8601String());
    });
  });

  group('AUD-AC-007/008 · queries are tenant-confined', () {
    test('a cross-tenant query is an error, not an empty result', () {
      final audit = _trail(ctx: _Ctx(const TenantId('tnt_a')));
      expect(
        () => audit.forTenant(const TenantId('tnt_b')),
        throwsA(isA<DomainError>()),
        reason: 'AUD-AC-007: attempting a cross-tenant read is an error',
      );
    });

    test('a query without a resolved tenant context throws', () {
      final ctx = _Ctx(null);
      final audit = _trail(ctx: ctx);
      expect(() => audit.recent(), throwsA(isA<TenantContextMissing>()));
      expect(() => audit.count, throwsA(isA<TenantContextMissing>()));
      expect(
        () => audit.forTenant(const TenantId('tnt_a')),
        throwsA(isA<TenantContextMissing>()),
      );
      ctx.enter(const TenantId('tnt_a'));
      expect(audit.count, 0, reason: 'resolved context answers, scoped');
    });
  });

  group('AUD-AC-009 · no method mixes tenants', () {
    test('recent, count and forTenant see one tenant; the control plane '
        'sees only the autonomy partition', () {
      final ctx = _Ctx(const TenantId('tnt_a'));
      final audit = _trail(ctx: ctx);
      const a = TenantId('tnt_a');
      const b = TenantId('tnt_b');
      audit.append(
        tenantId: a,
        actor: 'x',
        action: 'a.One',
        target: 't1',
      );
      audit.append(
        tenantId: b,
        actor: 'x',
        action: 'b.One',
        target: 't2',
      );
      audit.append(
        tenantId: const TenantId('autonomy'),
        actor: 'system',
        action: 'liboora.autonomy.runStarted',
        target: 'autonomy',
      );

      expect(audit.count, 1, reason: 'counts are scoped to tnt_a');
      expect(audit.recent().map((e) => e.tenantId), everyElement(a));
      expect(audit.forTenant(a).map((e) => e.tenantId), everyElement(a));

      final control = audit.controlPlaneEntries();
      expect(control, hasLength(1));
      expect(control.single.tenantId, const TenantId('autonomy'));
      expect(
        control.map((e) => e.tenantId),
        everyElement(isNot(anyOf(a, b))),
        reason: 'the control-plane read never returns a tenant entry '
            '(AUD-FR-016, AUD-AC-009)',
      );
    });
  });
}
