/// **TEN-BR-001 / TEN-AC-006 — a suspended tenant rejects all writes.**
///
/// Authority:
///  * `TEN-BR-001` (FROZEN `PRD-013` §4): *"A suspended tenant rejects all
///    writes. Bounded Context Map §8 L381 states this as an invariant of the
///    `Tenant` aggregate."*
///  * `TEN-AC-006` (`PRD-013` §8): *"A write attempted against a suspended
///    tenant is rejected."*
///  * `IMPL-818` — the implementation task: `Tenant.suspended` was stored but
///    nothing read it. The final audit closed that gap.
///
/// The enforcement point is the single choke point every tenant-partitioned
/// mutation passes through: `TenantPartitionedStore.put`/`remove` consult an
/// optional [TenantWriteGuard], which `AppContainer.boot` wires to the
/// container's tenant registry. Reads stay open — suspension freezes data,
/// it does not delete it — and `restore()` (which rebuilds partitions at
/// boot) bypasses `put` by design, so suspension can never strand a
/// tenant's own history.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:liboora/bootstrap/di.dart';
import 'package:liboora/platform/data/data.dart';
import 'package:liboora/platform/tenancy/tenancy.dart';
import 'package:liboora_contracts/liboora_contracts.dart';

void main() {
  group('TEN-BR-001 — the boot-wired guard refuses a suspended tenant', () {
    test(
      'a write against a suspended tenant is rejected (TEN-AC-006)',
      () async {
        final c = await AppContainer.boot();
        const tenant = TenantId('tnt_susp');
        c.enterScope(
          tenant: tenant,
          branch: const BranchId('brn_susp'),
          actor: 'tester',
        );

        // A tenant with no registry entry is allowed: TEN-BR-001 governs
        // suspended tenants only, and the registry here holds none. This also
        // proves the guard is wired (an unwired store would be indistinguishable
        // from an active one below).
        c.linkStudentAccount('9000000001', StudentRecordId('SR-1'));

        // Suspend.
        c.tenants.add(
          const Tenant(
            id: tenant,
            name: 'Suspended Library',
            tier: TenantTier.growth,
            suspended: true,
          ),
        );

        expect(
          () => c.linkStudentAccount('9000000002', StudentRecordId('SR-2')),
          throwsA(
            isA<DomainError>().having(
              (e) => e.code,
              'code',
              DomainErrorCode.tenantSuspended,
            ),
          ),
          reason: 'TEN-AC-006: a write against a suspended tenant is rejected.',
        );
      },
    );

    test('a suspended tenant\'s reads stay open', () async {
      // Suspension freezes data, it does not delete it: the frozen link
      // written before suspension is still resolvable.
      final c = await AppContainer.boot();
      const tenant = TenantId('tnt_susp_read');
      c.enterScope(
        tenant: tenant,
        branch: const BranchId('brn_susp_read'),
        actor: 'tester',
      );
      c.linkStudentAccount('9000000055', StudentRecordId('SR-55'));
      c.tenants.add(
        const Tenant(
          id: tenant,
          name: 'Suspended Library',
          tier: TenantTier.growth,
          suspended: true,
        ),
      );

      expect(
        c.studentRecordIdForPhone('9000000055'),
        StudentRecordId('SR-55'),
        reason: 'TEN-AC-006 rejects writes; it must not also hide the data.',
      );
    });
  });

  group('suspension freezes data without destroying it', () {
    test('restore() still loads a suspended tenant\'s rows', () {
      // restore() bypasses put() by design — rebuilding partitions at boot
      // is not a user mutation, and a suspended library's own data must load
      // so the account can be reinstated, not recreated.
      final ctx = MutableTenantContext();
      const tenant = TenantId('tnt_susp_restore');
      ctx.enter(
        tenant: tenant,
        branch: const BranchId('brn_x'),
        actor: 'tester',
        correlationId: 'suspension-test',
      );
      final durable = InMemoryKeyValueStore();
      // The boot-wired guard refuses writes only while the tenant is
      // suspended; before suspension the same store accepts them.
      var suspended = false;
      final store = TenantPartitionedStore<String>(
        ctx,
        durable: durable,
        namespace: 'test_suspension_links',
        encode: (s) => s,
        decode: (s) => s,
        writeGuard: (id) {
          if (suspended) {
            throw const DomainError(
              DomainErrorCode.tenantSuspended,
              'suspended',
            );
          }
        },
      );

      store.put('9000000001', 'SR-1');
      expect(store.count, 1);

      suspended = true;
      // Suspended: a NEW write is refused…
      expect(
        () => store.put('9000000002', 'SR-2'),
        throwsA(isA<DomainError>()),
      );
      // …and so is a removal (a suspended tenant cannot erase rows either).
      expect(() => store.remove('9000000001'), throwsA(isA<DomainError>()));

      // …but the frozen rows survive, and a fresh boot's restore() still
      // loads every one of them.
      final fresh = TenantPartitionedStore<String>(
        ctx,
        durable: durable,
        namespace: 'test_suspension_links',
        encode: (s) => s,
        decode: (s) => s,
      );
      expect(fresh.restore(), 1);
      expect(fresh.get('9000000001'), 'SR-1');
    });
  });
}
