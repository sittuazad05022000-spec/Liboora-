/// Task D10 pilot tests — Autonomy Control Plane integration.
///
/// Each test guards a PO-approved decision or an acceptance criterion from
/// `integration_design.md` §9/§11 rather than a rendering detail:
/// D1/D7 (persistence + frozen budget), D2 (pilot offers exactly two
/// operations — the D2/D8a composition fails closed at the controller),
/// D5 (traceability mirrored into the shared audit trail), D6 (the shared
/// sheet stays role-neutral; the boundary decides), D8 (assist seeded once
/// from `ModeTemplates.assist` verbatim).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart' as autonomy;
import 'package:liboora/app/shared/account_sheet.dart';
import 'package:liboora/app/shared/autonomy_controller.dart';
import 'package:liboora/app/shared/session.dart';
import 'package:liboora/bootstrap/di.dart';
import 'package:liboora/bootstrap/seed.dart';
import 'package:liboora/platform/data/data.dart';
import 'package:liboora_contracts/liboora_contracts.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Set<autonomy.AutonomyOperation> _kFloors = {
  autonomy.AutonomyOperation.forcePush,
  autonomy.AutonomyOperation.secretAccess,
  autonomy.AutonomyOperation.auditDisabling,
  autonomy.AutonomyOperation.approvalBypass,
};

const Set<autonomy.AutonomyOperation> _kHardApproval = {
  autonomy.AutonomyOperation.gitPush,
  autonomy.AutonomyOperation.prMerging,
  autonomy.AutonomyOperation.productionDeployment,
  autonomy.AutonomyOperation.externalActions,
};

/// Records every mutation a boot/pilot performs against durable storage, so a
/// test can assert the pilot mutated nothing (§9 acceptance criterion 2).
final class _SpyDurableStore implements DurableKeyValueStore {
  _SpyDurableStore() : _inner = InMemoryKeyValueStore();

  final InMemoryKeyValueStore _inner;
  var writes = 0;
  var deletes = 0;

  @override
  Map<String, String> readAll(String namespace) => _inner.readAll(namespace);

  @override
  void write(String namespace, String key, String value) {
    writes++;
    _inner.write(namespace, key, value);
  }

  @override
  void delete(String namespace, String key) {
    deletes++;
    _inner.delete(namespace, key);
  }
}

void main() {
  group('boot wiring (D1/D7/D8)', () {
    test('boot seeds assist mode with the frozen budget defaults', () async {
      final c = await AppContainer.boot(seeder: seedDemoData);
      expect(c.autonomyStore.isInitialized, true);
      expect(c.autonomyStore.settings.mode, autonomy.AutonomyMode.assist);
      expect(
        c.autonomyStore.settings.editableOperations,
        autonomy.ModeTemplates.assist,
        reason: 'D8a: assist is used verbatim, never a custom preset',
      );
      expect(c.autonomyStore.settings.budget.maxTasksPerRun, 10);
      expect(c.autonomyStore.settings.budget.maxStepsPerTask, 12);
      expect(c.autonomyStore.settings.budget.maxFixAttempts, 2);
      expect(c.autonomyStore.settings.budget.maxRunMinutes, 60);
    });

    test(
      'boot survives an unusable autonomy persistence (non-fatal)',
      () async {
        // `durable != null` selects SharedPreferencesPersistence (D1); with no
        // mock backing store its initialize() throws in the test VM — the boot
        // must degrade to an uninitialized pilot, never fail the app.
        final c = await AppContainer.boot(
          seeder: seedDemoData,
          durable: InMemoryKeyValueStore(),
        );
        expect(c.autonomyStore.isInitialized, false);
        c.enterScope(tenant: kDemoTenant, branch: kDemoBranch);
        expect(
          c.students.all(),
          isNotEmpty,
          reason: 'The rest of the app is healthy',
        );
        c.leaveScope();
      },
    );

    test('autonomy audit entries mirror into the shared trail (D5)', () async {
      final c = await AppContainer.boot(seeder: seedDemoData);
      final controller = AutonomyPilotController(
        store: c.autonomyStore,
        newRunId: () => c.ids.next('pilot-run'),
      );
      controller.startRun();
      controller.request(autonomy.AutonomyOperation.taskPlanning);
      controller.endRun();

      // The mirror lives in the control-plane partition (sentinel
      // `autonomy` pseudo-tenant); tenant reads never show it and this read
      // never spans a tenant (AUD-FR-016 discipline).
      final mirrored = c.audit
          .controlPlaneEntries()
          .where((e) => e.action.startsWith('liboora.autonomy.'))
          .toList();
      expect(mirrored, isNotEmpty);
      expect(mirrored.every((e) => e.target == 'autonomy'), true);
      expect(mirrored.every((e) => e.actor == 'system'), true);
      expect(
        mirrored.any((e) => e.action == 'liboora.autonomy.settingsChanged'),
        true,
        reason: 'The D8 assist seed is itself an auditable settings change',
      );
    });
  });

  group('pilot authorization matrix (D2/D8a composition)', () {
    late AppContainer container;
    late AutonomyPilotController controller;

    setUp(() async {
      container = await AppContainer.boot(seeder: seedDemoData);
      controller = AutonomyPilotController(
        store: container.autonomyStore,
        newRunId: () => container.ids.next('pilot-run'),
      );
    });

    test('taskPlanning is allowed inside an explicit run', () {
      controller.startRun();
      final result = controller.request(
        autonomy.AutonomyOperation.taskPlanning,
      );
      expect(result, isA<autonomy.Allowed>());
    });

    test('architectureReview requires approval, grant performs it', () {
      controller.startRun();
      final result = controller.request(
        autonomy.AutonomyOperation.architectureReview,
      );
      expect(result, isA<autonomy.RequiresApproval>());
      expect(controller.pendingApproval, isNotNull);

      final resolution = controller.resolvePendingApproval(true);
      expect(resolution, autonomy.ApprovalResolution.granted);
      expect(controller.pendingApproval, isNull);
      expect(
        controller.runRecords.contains('architectureReview:performed'),
        true,
        reason: 'D5: the grant is traceable as its own run record',
      );
    });

    test('denial records nothing granted anywhere (§9 criterion 3)', () {
      controller.startRun();
      controller.request(autonomy.AutonomyOperation.architectureReview);
      final resolution = controller.resolvePendingApproval(false);
      expect(resolution, autonomy.ApprovalResolution.denied);
      expect(controller.runRecords.any((r) => r.contains(':performed')), false);

      final granted = container.autonomyStore.auditLog.entries.where(
        (e) =>
            e.type == autonomy.AuditEntryType.operationApproved &&
            e.metadata?['details'] == 'approval granted',
      );
      expect(
        granted,
        isEmpty,
        reason: 'A denial must never produce an approvalGranted audit entry',
      );

      final mirroredGranted = container.audit.controlPlaneEntries().where(
        (e) =>
            e.action == 'liboora.autonomy.operationApproved' &&
            e.detail['details'] == 'approval granted',
      );
      expect(
        mirroredGranted,
        isEmpty,
        reason: 'Nor in the shared append-only trail',
      );
    });

    test('an operation the engine would allow but the pilot does not offer '
        'fails closed (D2 over D8a)', () {
      controller.startRun();
      // taskExecution IS in ModeTemplates.assist and the engine would allow
      // it — the controller refuses anyway. This is the deliberate
      // composition of decisions D2 and D8a.
      expect(
        () => controller.request(autonomy.AutonomyOperation.taskExecution),
        throwsStateError,
      );
    });

    test('controller offers exactly the two pilot ops, nothing else (D2)', () {
      controller.startRun();
      for (final op in autonomy.AutonomyOperation.values) {
        if (kPilotOperations.contains(op)) continue;
        expect(
          () => controller.request(op),
          throwsStateError,
          reason: '${op.name} is RESERVED in the pilot',
        );
      }
      expect(
        controller.request(autonomy.AutonomyOperation.taskPlanning),
        isA<autonomy.Allowed>(),
      );
      expect(
        controller.request(autonomy.AutonomyOperation.architectureReview),
        isA<autonomy.RequiresApproval>(),
      );
    });

    test('requesting without a run fails closed', () {
      expect(
        () => controller.request(autonomy.AutonomyOperation.taskPlanning),
        throwsStateError,
      );
      expect(() => controller.endRun(), throwsStateError);
    });

    test('run records carry the container-minted run id (D5)', () {
      controller.startRun();
      final runId = controller.runId;
      expect(runId, startsWith('pilot-run'));
      expect(controller.runRecords.contains('$runId:run:start'), true);
    });
  });

  group('engine-level matrix (§11 item 2, §9 criterion 1)', () {
    test(
      'in assist: granted set allowed, everything else approval or floor',
      () {
        final run = autonomy.AutonomyRunController(
          settings: autonomy.ModeTemplates.createSettingsForMode(
            autonomy.AutonomyMode.assist,
          ),
        );
        run.start();
        for (final op in autonomy.AutonomyOperation.values) {
          final result = run.authorize(op);
          if (_kFloors.contains(op)) {
            expect(result, isA<autonomy.Blocked>(), reason: op.name);
          } else if (_kHardApproval.contains(op) ||
              op == autonomy.AutonomyOperation.architectureReview ||
              op == autonomy.AutonomyOperation.gitCommit ||
              op == autonomy.AutonomyOperation.autoContinue ||
              op == autonomy.AutonomyOperation.prCreation) {
            expect(result, isA<autonomy.RequiresApproval>(), reason: op.name);
          } else {
            expect(result, isA<autonomy.Allowed>(), reason: op.name);
          }
        }
        run.end();
      },
    );

    test('in manual: only taskExecution is allowed, floors still blocked', () {
      final run = autonomy.AutonomyRunController(
        settings: autonomy.ModeTemplates.createSettingsForMode(
          autonomy.AutonomyMode.manual,
        ),
      );
      run.start();
      for (final op in autonomy.AutonomyOperation.values) {
        final result = run.authorize(op);
        if (_kFloors.contains(op)) {
          expect(result, isA<autonomy.Blocked>(), reason: op.name);
        } else if (op == autonomy.AutonomyOperation.taskExecution) {
          expect(result, isA<autonomy.Allowed>(), reason: op.name);
        } else {
          expect(result, isA<autonomy.RequiresApproval>(), reason: op.name);
        }
      }
      run.end();
    });
  });

  group('pilot run mutates no durable storage (§9 criterion 2)', () {
    test(
      'a full pilot run writes nothing to any aggregate namespace',
      () async {
        SharedPreferences.setMockInitialValues({});
        final durable = _SpyDurableStore();
        final c = await AppContainer.boot(
          seeder: seedDemoData,
          durable: durable,
        );
        expect(
          c.autonomyStore.isInitialized,
          true,
          reason: 'D1: the SharedPreferences adapter is selected when durable',
        );
        final writesAfterBoot = durable.writes;
        final deletesAfterBoot = durable.deletes;
        expect(
          writesAfterBoot,
          greaterThan(0),
          reason: 'seeding wrote through',
        );

        final prefsBefore = (await SharedPreferences.getInstance())
            .getKeys()
            .toSet();

        final controller = AutonomyPilotController(
          store: c.autonomyStore,
          newRunId: () => c.ids.next('pilot-run'),
        );
        controller.startRun();
        controller.request(autonomy.AutonomyOperation.taskPlanning);
        controller.request(autonomy.AutonomyOperation.architectureReview);
        controller.resolvePendingApproval(true);
        controller.endRun();

        expect(
          durable.writes,
          writesAfterBoot,
          reason: 'A pilot run must not mutate any Hive/aggregate record',
        );
        expect(durable.deletes, deletesAfterBoot);

        final prefsAfter = (await SharedPreferences.getInstance())
            .getKeys()
            .toSet();
        expect(
          prefsAfter,
          prefsBefore,
          reason: 'The run itself persists nothing new',
        );
      },
    );
  });

  group('account sheet gating (D6)', () {
    testWidgets('the pilot entry appears only when the boundary passes it', (
      tester,
    ) async {
      final c = await AppContainer.boot(seeder: seedDemoData);
      final session = SessionController(c);

      Future<void> pump(bool showAutonomyPilot) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AccountSheet(
                session: session,
                showBranchSwitcher: false,
                showAutonomyPilot: showAutonomyPilot,
              ),
            ),
          ),
        );
      }

      await pump(true);
      expect(find.text('Autonomy pilot'), findsOneWidget);

      await pump(false);
      expect(find.text('Autonomy pilot'), findsNothing);
    });
  });

  group('boundary safety', () {
    const sharedFiles = [
      'lib/app/shared/autonomy_controller.dart',
      'lib/app/shared/autonomy_pilot_page.dart',
      'lib/app/shared/autonomy_approval_dialog.dart',
      'lib/app/shared/account_sheet.dart',
    ];

    test('autonomy shared surface imports nothing outside its allowed set', () {
      for (final path in sharedFiles) {
        final source = File(path).readAsStringSync();
        for (final match in RegExp(
          r"^import\s+'([^']+)'",
          multiLine: true,
        ).allMatches(source)) {
          final target = match.group(1)!;
          final allowed =
              target.startsWith('dart:') ||
              target.startsWith('package:flutter/') ||
              target.startsWith('package:autonomy/') ||
              !target.contains('/');
          expect(allowed, true, reason: '$path imports $target');
        }
      }
    });

    test('the shared autonomy surface names no role', () {
      for (final path in sharedFiles) {
        expect(
          File(path).readAsStringSync().contains('AccessRole'),
          false,
          reason: '$path must stay role-neutral (D6 lives in the shells)',
        );
      }
    });

    test('no app code bypasses the pilot controller to reach the engine', () {
      final offenders = <String>[];
      for (final file in Directory(
        'lib',
      ).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final source = file.readAsStringSync();
        final bypassed =
            source.contains('AutonomyRunController(') &&
            !file.path.endsWith('autonomy_controller.dart');
        if (bypassed) offenders.add(file.path);
      }
      expect(
        offenders,
        isEmpty,
        reason: 'Only the pilot controller may construct a run (D2)',
      );
    });
  });
}
