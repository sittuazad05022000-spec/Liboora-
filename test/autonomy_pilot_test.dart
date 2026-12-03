/// Task D10 pilot tests — Autonomy Control Plane integration.
///
/// Each test guards a PO-approved decision rather than a rendering detail:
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

    test('autonomy audit entries mirror into the shared trail (D5)', () async {
      final c = await AppContainer.boot(seeder: seedDemoData);
      final controller = AutonomyPilotController(
        store: c.autonomyStore,
        newRunId: () => c.ids.next('pilot-run'),
      );
      controller.startRun();
      controller.request(autonomy.AutonomyOperation.taskPlanning);
      controller.endRun();

      final mirrored = c.audit
          .recent(50)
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
        container.autonomyStore.runRecords.contains(
          'architectureReview:performed',
        ),
        true,
        reason: 'D5: the grant is traceable as its own run record',
      );
    });

    test('architectureReview denial is recorded, nothing performed', () {
      controller.startRun();
      controller.request(autonomy.AutonomyOperation.architectureReview);
      final resolution = controller.resolvePendingApproval(false);
      expect(resolution, autonomy.ApprovalResolution.denied);
      expect(
        container.autonomyStore.runRecords.any((r) => r.contains(':performed')),
        false,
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

    test('reserved approval-gated and floor operations fail closed (D2)', () {
      controller.startRun();
      for (final operation in {
        autonomy.AutonomyOperation.gitCommit,
        autonomy.AutonomyOperation.gitPush,
        autonomy.AutonomyOperation.forcePush,
        autonomy.AutonomyOperation.approvalBypass,
      }) {
        expect(
          () => controller.request(operation),
          throwsStateError,
          reason: '${operation.name} is RESERVED in the pilot',
        );
      }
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
      final runId = controller.run?.runId;
      expect(runId, startsWith('pilot-run'));
      expect(
        container.autonomyStore.runRecords.contains('$runId:run:start'),
        true,
      );
    });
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
  });
}
