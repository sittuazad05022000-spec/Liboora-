/// `BC-21` Entitlement — the D-014-05 acceptance harness (partial, by design).
///
/// Pins the criteria the D-014-02 (explicit `tenantId`) and D-014-03
/// (fail-loud tier) repairs satisfy, against FROZEN `PRD-014`:
///
///   * `ENT-AC-008` — an unresolvable tenant raises an error; no tier, limit
///     or gate is assigned by default (`ENT-FR-009`, `ENT-BR-007`,
///     `MP-GBR-07`).
///   * `ENT-AC-011` — the decision surface is `check(tenantId, feature,
///     delta)` with `tenantId` explicit (`ENT-FR-012`/`013`/`014`); pinned
///     behaviorally, since the signature is compile-time.
///   * The E-17 gate semantics: within-limit passes, over-limit throws
///     `entitlementExceeded`, `delta` is honoured, unlimited tiers pass, and
///     usage recording feeds `remaining`.
///
/// ⛔ NOT proven here, per SID-4.56 ("a rule that cannot be checked SHALL be
/// treated as unmet"): `ENT-AC-002` and `ENT-AC-003` depend on `D-014-01`
/// (limits derivable from `billing.EntitlementChanged` events) and
/// `D-014-04` (usage persistence) — architecture judgements, with no billing
/// BC in V1 (`ADR-0130`: student payment is cash-only; the platform charge
/// is V2). They remain unmet, not claimed.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:liboora/platform/business/business.dart';
import 'package:liboora_contracts/liboora_contracts.dart';

final class _Ctx implements TenantContext {
  const _Ctx();
  @override
  TenantId get tenantId => const TenantId('tnt_a');
  @override
  BranchId get branchId => BranchId('brn_a');
  @override
  String? get actorId => 'owner_1';
  @override
  bool get hasTenant => true;
  @override
  String get correlationId => 'corr';
}

EntitlementService _service() {
  final s = EntitlementService(const _Ctx());
  s.registerTenant(const TenantId('tnt_a'), PlanTier.growth);
  return s;
}

void main() {
  group('ENT-AC-008 · an unresolvable tenant fails loudly', () {
    test('check for an unregistered tenant raises; nothing is defaulted', () {
      final s = _service();
      expect(
        () => s.check(
          const TenantId('tnt_unknown'),
          Feature.students,
        ),
        throwsA(isA<DomainError>()),
        reason: 'D-014-03 repair: no tier, limit or gate is assigned by '
            'default (ENT-FR-009, ENT-BR-007, MP-GBR-07)',
      );
    });

    test('the ambient reads refuse an unregistered tenant too', () {
      final s = EntitlementService(
        const _Ctx(),
        tierSource: RegisteredTierSource(),
      );
      expect(() => s.limitFor(Feature.students), throwsA(isA<DomainError>()));
      expect(
        () => s.isEnabled(Feature.advancedReports),
        throwsA(isA<DomainError>()),
      );
    });
  });

  group('ENT-AC-011 · check(tenantId, feature, delta), tenantId explicit', () {
    test('within the limit the gate passes', () {
      final s = _service();
      expect(
        () => s.check(const TenantId('tnt_a'), Feature.students),
        returnsNormally,
      );
    });

    test('over the limit the gate throws entitlementExceeded', () {
      final s = _service();
      final t = const TenantId('tnt_a');
      s.recordUsage(Feature.students, 300); // growth limit reached
      expect(
        () => s.check(t, Feature.students),
        throwsA(
          isA<DomainError>().having(
            (e) => e.code,
            'code',
            DomainErrorCode.entitlementExceeded,
          ),
        ),
      );
    });

    test('delta is honoured', () {
      final s = _service();
      final t = const TenantId('tnt_a');
      s.recordUsage(Feature.students, 299);
      expect(() => s.check(t, Feature.students), returnsNormally);
      expect(
        () => s.check(t, Feature.students, delta: 2),
        throwsA(isA<DomainError>()),
        reason: '299 used + 2 delta breaches the growth limit of 300',
      );
    });

    test('an unlimited tier passes regardless of usage', () {
      final s = _service();
      final t = const TenantId('tnt_a');
      s.registerTenant(t, PlanTier.pro);
      s.recordUsage(Feature.students, 100000);
      expect(() => s.check(t, Feature.students), returnsNormally);
      expect(s.remaining(Feature.students), isNull);
    });
  });

  group('E-17 gate semantics', () {
    test('usage recording and remaining track the same key', () {
      final s = _service();
      final t = const TenantId('tnt_a');
      expect(s.remaining(Feature.students), 300);
      s.recordUsage(Feature.students, 2);
      expect(s.usageOf(Feature.students), 2);
      expect(s.remaining(Feature.students), 298);
    });

    test('feature gates follow the tier', () {
      final s = _service();
      final t = const TenantId('tnt_a');
      expect(s.isEnabled(Feature.advancedReports), isTrue); // growth
      s.registerTenant(t, PlanTier.starter);
      expect(s.isEnabled(Feature.advancedReports), isFalse);
      expect(
        () => s.requireFeature(Feature.advancedReports),
        throwsA(
          isA<DomainError>().having(
            (e) => e.code,
            'code',
            DomainErrorCode.featureNotEnabled,
          ),
        ),
      );
    });

    test('registering on a read-only tier source is refused', () {
      final s = EntitlementService(
        const _Ctx(),
        tierSource: _ReadOnlyTiers(),
      );
      expect(
        () => s.registerTenant(const TenantId('tnt_x'), PlanTier.pro),
        throwsA(isA<StateError>()),
      );
    });
  });
}

final class _ReadOnlyTiers implements TenantTierSource {
  @override
  PlanTier tierOf(TenantId tenantId) => PlanTier.growth;
}
