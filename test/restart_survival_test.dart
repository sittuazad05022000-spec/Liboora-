/// **Restart survival for the stores the final audit made durable.**
///
/// Three stores were previously rebuilt empty on every boot, which broke the
/// app in two distinct ways and silently discarded owner work:
///
///  * F1 — BC-06 `branch_policies` / `branch_displays` were not persisted, so
///    a restored boot left `Session.branchInfo`'s `all.first` fallback facing
///    an empty list and crashed with a `StateError` on every restart.
///  * F11b — `student_account_links` were seeded only into memory, so after a
///    restart no student dashboard could resolve its subject by phone.
///
/// Both must survive `AppContainer.boot` → dispose → `AppContainer.boot`
/// over the same durable storage, with the seeder NOT running a second time.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:liboora/bootstrap/di.dart';
import 'package:liboora/bootstrap/seed.dart';
import 'package:liboora/platform/data/data.dart';

void main() {
  group('restart · the stores the audit made durable', () {
    test('BC-06 branch facts survive a restart (F1)', () async {
      final durable = InMemoryKeyValueStore();
      final first = await AppContainer.boot(
        seeder: seedDemoData,
        durable: durable,
      );
      first.enterScope(tenant: kDemoTenant, branch: kDemoBranch);
      final seededViews = first.branchViews();
      expect(
        seededViews,
        isNotEmpty,
        reason: 'The seeder wrote no branch displays.',
      );
      first.leaveScope();

      expect(
        durable.readAll('branch_policies'),
        isNotEmpty,
        reason:
            'Branch policies were left out of the durable codecs, so an owner '
            'edit to opening hours would silently vanish on restart.',
      );
      expect(
        durable.readAll('branch_displays'),
        isNotEmpty,
        reason: 'Branch displays must survive restart like any BC-06 fact.',
      );

      // The exact regression this fixes: a restored boot left the branch
      // maps empty, and Session.branchInfo's all.first fallback threw a
      // StateError on every screen that renders a branch label.
      final second = await AppContainer.boot(
        seeder: seedDemoData,
        durable: durable,
      );
      second.enterScope(tenant: kDemoTenant, branch: kDemoBranch);
      expect(
        second.branchViews().map((b) => (b.id, b.name)).toList(),
        seededViews.map((b) => (b.id, b.name)).toList(),
        reason:
            'Branch facts differ across restart — either they were not '
            'restored, or the seeder ran again and disturbed them.',
      );
      // branchInfo renders branchViews().first when the active id is
      // unknown, so a non-empty restored view set is exactly what kept
      // Session.branchInfo from throwing StateError on every restart.
      expect(
        second.branchViews().first.name,
        isNotEmpty,
        reason: 'A restored boot must render a branch label, not crash.',
      );
      second.leaveScope();
    });

    test('student account links survive a restart (F11b)', () async {
      final durable = InMemoryKeyValueStore();
      final first = await AppContainer.boot(
        seeder: seedDemoData,
        durable: durable,
      );
      first.enterScope(tenant: kDemoTenant, branch: kDemoBranch);
      const demoPhone = '9810000004';
      final seededLink = first.studentRecordIdForPhone(demoPhone);
      expect(
        seededLink,
        isNotNull,
        reason: 'The seeder must link the demo account to its student.',
      );
      first.leaveScope();

      expect(
        durable.readAll('student_account_links'),
        isNotEmpty,
        reason:
            'Links lived only in memory, so after a restart every student '
            'dashboard lost its subject and rendered nothing.',
      );

      final second = await AppContainer.boot(
        seeder: seedDemoData,
        durable: durable,
      );
      second.enterScope(tenant: kDemoTenant, branch: kDemoBranch);
      expect(
        second.studentRecordIdForPhone(demoPhone),
        seededLink,
        reason:
            'The restored link must resolve to the same student record, or '
            'the student dashboard is dead after restart.',
      );
      second.leaveScope();
    });
  });
}
