import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('AutonomyRunController lifecycle', () {
    test('start and end transition isRunning with run records', () {
      final records = <String>[];
      final controller = AutonomyRunController(
        settings: AutonomySettings.defaults(),
        onRunRecord: records.add,
      );
      expect(controller.isRunning, false);
      controller.start();
      expect(controller.isRunning, true);
      expect(records, ['run:start']);
      controller.end();
      expect(controller.isRunning, false);
      expect(records, ['run:start', 'run:end']);
    });

    test('double start throws', () {
      final controller = AutonomyRunController(
        settings: AutonomySettings.defaults(),
      );
      controller.start();
      expect(() => controller.start(), throwsStateError);
      controller.end();
    });

    test('end without start throws', () {
      final controller = AutonomyRunController(
        settings: AutonomySettings.defaults(),
      );
      expect(() => controller.end(), throwsStateError);
    });

    test('operations before start throw', () {
      final controller = AutonomyRunController(
        settings: AutonomySettings.defaults(),
      );
      expect(() => controller.authorize(AutonomyOperation.taskExecution),
          throwsStateError);
      expect(() => controller.beginTask(), throwsStateError);
      expect(() => controller.recordStep(), throwsStateError);
      expect(() => controller.recordFixAttempt(), throwsStateError);
      expect(() => controller.budget, throwsStateError);
    });

    test('operations after end throw', () {
      final controller = AutonomyRunController(
        settings: AutonomySettings.defaults(),
      );
      controller.start();
      controller.end();
      expect(() => controller.authorize(AutonomyOperation.taskExecution),
          throwsStateError);
      expect(() => controller.beginTask(), throwsStateError);
      expect(() => controller.endTask(), throwsStateError);
      expect(() => controller.recordStep(), throwsStateError);
      expect(() => controller.recordFixAttempt(), throwsStateError);
      expect(() => controller.budget, throwsStateError);
    });
  });

  group('AutonomyRunController authorization', () {
    test('granted operation is allowed and audited', () {
      final auditLog = AuditLog();
      final records = <String>[];
      final controller = AutonomyRunController(
        settings: ModeTemplates.createSettingsForMode(AutonomyMode.assist),
        auditLog: auditLog,
        onRunRecord: records.add,
      );
      controller.start();
      final result = controller.authorize(AutonomyOperation.taskExecution);
      expect(result, isA<Allowed>());
      expect(
        auditLog.entries.any((e) => e.type == AuditEntryType.operationApproved),
        true,
      );
      expect(records, contains('taskExecution:allowed'));
      controller.end();
    });

    test('security floor operation is blocked and audited', () {
      final auditLog = AuditLog();
      final controller = AutonomyRunController(
        settings:
            ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted),
        auditLog: auditLog,
      );
      controller.start();
      final result = controller.authorize(AutonomyOperation.approvalBypass);
      expect(result, isA<Blocked>());
      expect(
        auditLog.entries.any((e) => e.type == AuditEntryType.operationBlocked),
        true,
      );
      controller.end();
    });

    test('hard-approval operation requests approval and can be resolved', () {
      final auditLog = AuditLog();
      final controller = AutonomyRunController(
        settings:
            ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted),
        auditLog: auditLog,
      );
      controller.start();
      final result = controller.authorize(AutonomyOperation.gitPush);
      expect(result, isA<RequiresApproval>());
      expect(
        auditLog.entries.any((e) => e.type == AuditEntryType.approvalRequested),
        true,
      );

      final request = (result as RequiresApproval).request;
      final denied = controller.resolveApproval(request, false);
      expect(denied, ApprovalResolution.denied);
      final granted = controller.resolveApproval(request, true);
      expect(granted, ApprovalResolution.granted);

      final decisions = auditLog.entries
          .where((e) => e.type == AuditEntryType.operationBlocked)
          .toList();
      expect(decisions, hasLength(1));
      expect(decisions.last.metadata?['reason'], 'approval denied');
      controller.end();
    });

    test('manual mode settings authorize taskExecution inside started run', () {
      final controller = AutonomyRunController(
        settings: ModeTemplates.createSettingsForMode(AutonomyMode.manual),
      );
      controller.start();
      final result = controller.authorize(AutonomyOperation.taskExecution);
      expect(result, isA<Allowed>());
      controller.end();
    });

    test('ungranted operation fails closed with approval request', () {
      final controller = AutonomyRunController(
        settings: const AutonomySettings(
          mode: AutonomyMode.assist,
          editableOperations: {AutonomyOperation.taskExecution},
          operationPolicies: {},
        ),
      );
      controller.start();
      final result = controller.authorize(AutonomyOperation.gitCommit);
      expect(result, isA<RequiresApproval>());
      expect(
        (result as RequiresApproval).request.reason,
        contains('not granted'),
      );
      controller.end();
    });
  });

  group('AutonomyRunController budget integration', () {
    test('task budget limits beginTask within a run', () {
      final auditLog = AuditLog();
      final controller = AutonomyRunController(
        settings: AutonomySettings(
          mode: AutonomyMode.assist,
          editableOperations: ModeTemplates.assist,
          operationPolicies:
              ModeTemplates.defaultPoliciesForMode(AutonomyMode.assist),
          budget: const AutonomyBudget(maxTasksPerRun: 2),
        ),
        auditLog: auditLog,
      );
      controller.start();
      expect(controller.beginTask(), true);
      expect(controller.recordStep(), true);
      controller.endTask();
      expect(controller.beginTask(), true);
      controller.endTask();
      expect(controller.beginTask(), false);
      expect(
        auditLog.entries.any((e) => e.type == AuditEntryType.budgetExceeded),
        true,
      );
      controller.end();
    });

    test('exhausted run time blocks authorization', () {
      final auditLog = AuditLog();
      var now = DateTime(2026, 1, 1, 8);
      final controller = AutonomyRunController(
        settings: ModeTemplates.createSettingsForMode(AutonomyMode.assist),
        auditLog: auditLog,
        clock: () => now,
      );
      controller.start();
      now = now.add(const Duration(minutes: 60));
      final result = controller.authorize(AutonomyOperation.taskExecution);
      expect(result, isA<Blocked>());
      expect((result as Blocked).reason, contains('budget exhausted'));
      expect(
        auditLog.entries.any((e) => e.type == AuditEntryType.budgetExceeded),
        true,
      );
      controller.end();
    });

    test('steps and fix attempts route through the tracker', () {
      final controller = AutonomyRunController(
        settings: AutonomySettings(
          mode: AutonomyMode.assist,
          editableOperations: ModeTemplates.assist,
          operationPolicies:
              ModeTemplates.defaultPoliciesForMode(AutonomyMode.assist),
          budget: const AutonomyBudget(
            maxTasksPerRun: 5,
            maxStepsPerTask: 1,
            maxFixAttempts: 1,
          ),
        ),
      );
      controller.start();
      expect(controller.beginTask(), true);
      expect(controller.recordStep(), true);
      expect(controller.recordStep(), false);
      expect(controller.recordFixAttempt(), true);
      expect(controller.recordFixAttempt(), false);
      controller.endTask();
      controller.end();
    });
  });

  group('AutonomyRunController approval resolution integrity (Phase 8)', () {
    test('forged request never issued by this run is rejected', () {
      final auditLog = AuditLog();
      final controller = AutonomyRunController(
        settings:
            ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted),
        auditLog: auditLog,
      );
      controller.start();
      final forged = ApprovalRequest(
        operation: AutonomyOperation.gitPush,
        reason: 'forged',
        requestedAt: DateTime.now(),
      );
      expect(
        () => controller.resolveApproval(forged, true),
        throwsStateError,
      );
      expect(
        auditLog.entries.any((e) => e.message.contains('approval granted')),
        false,
        reason: 'Forged approvals must never be audited as granted',
      );
      controller.end();
    });

    test('request from a previous run is rejected after restart', () {
      final controller = AutonomyRunController(
        settings:
            ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted),
      );
      controller.start();
      final result = controller.authorize(AutonomyOperation.gitPush);
      final request = (result as RequiresApproval).request;
      expect(controller.resolveApproval(request, true),
          ApprovalResolution.granted);
      controller.end();

      controller.start();
      expect(
        () => controller.resolveApproval(request, true),
        throwsStateError,
      );
      controller.end();
    });

    test('resolveApproval before start throws', () {
      final controller = AutonomyRunController(
        settings:
            ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted),
      );
      final request = ApprovalRequest(
        operation: AutonomyOperation.gitPush,
        reason: 'test',
        requestedAt: DateTime.now(),
      );
      expect(
        () => controller.resolveApproval(request, true),
        throwsStateError,
      );
    });

    test('issued request resolves exactly as authorized', () {
      final controller = AutonomyRunController(
        settings:
            ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted),
      );
      controller.start();
      final result = controller.authorize(AutonomyOperation.prMerging);
      final request = (result as RequiresApproval).request;
      expect(controller.resolveApproval(request, true),
          ApprovalResolution.granted);
      controller.end();
    });
  });

  group('AutonomyRunController store integration', () {
    test('controller runs on settings loaded by the store', () async {
      final persistence = InMemoryPersistence();
      await persistence.write('{"schemaVersion":0,"mode":"assist"}');
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();

      final auditLog = AuditLog();
      final records = <String>[];
      final controller = AutonomyRunController(
        settings: store.settings,
        auditLog: auditLog,
        onRunRecord: records.add,
      );
      controller.start();
      expect(
        controller.authorize(AutonomyOperation.taskExecution),
        isA<Allowed>(),
      );
      expect(
        controller.authorize(AutonomyOperation.gitPush),
        isA<RequiresApproval>(),
      );
      controller.beginTask();
      controller.recordStep();
      controller.endTask();
      controller.end();
      expect(records.first, 'run:start');
      expect(records.last, 'run:end');
      expect(store.settings.editableOperations, ModeTemplates.assist);
      await store.close();
    });
  });

  group('AutonomyRunController trace extension', () {
    test('runId prefixes run records when provided', () {
      final records = <String>[];
      final controller = AutonomyRunController(
        settings: AutonomySettings.defaults(),
        runId: 'run-42',
        onRunRecord: records.add,
      );
      controller.start();
      controller.end();
      expect(records, ['run-42:run:start', 'run-42:run:end']);
    });

    test('runId null keeps legacy unprefixed records', () {
      final records = <String>[];
      final controller = AutonomyRunController(
        settings: AutonomySettings.defaults(),
        onRunRecord: records.add,
      );
      controller.start();
      controller.end();
      expect(records, ['run:start', 'run:end']);
    });

    test('audit entries carry runId and correlationId metadata', () {
      final auditLog = AuditLog();
      final controller = AutonomyRunController(
        settings: ModeTemplates.createSettingsForMode(AutonomyMode.assist),
        auditLog: auditLog,
        runId: 'run-42',
      );
      controller.start();
      controller.authorize(
        AutonomyOperation.taskExecution,
        correlationId: 'corr-7',
      );
      final approved = auditLog.entries
          .where((e) => e.type == AuditEntryType.operationApproved)
          .single;
      expect(approved.metadata?['runId'], 'run-42');
      expect(approved.metadata?['correlationId'], 'corr-7');
    });

    test('audit entries omit metadata keys when unset', () {
      final auditLog = AuditLog();
      final controller = AutonomyRunController(
        settings: ModeTemplates.createSettingsForMode(AutonomyMode.assist),
        auditLog: auditLog,
      );
      controller.start();
      controller.authorize(AutonomyOperation.taskExecution);
      final approved = auditLog.entries
          .where((e) => e.type == AuditEntryType.operationApproved)
          .single;
      expect(approved.metadata?.containsKey('runId'), false);
      expect(approved.metadata?.containsKey('correlationId'), false);
      expect(approved.metadata?['details'], 'authorized in run');
    });

    test('approval resolution carries trace metadata', () {
      final auditLog = AuditLog();
      final controller = AutonomyRunController(
        settings: ModeTemplates.createSettingsForMode(AutonomyMode.assist),
        auditLog: auditLog,
        runId: 'run-42',
      );
      controller.start();
      final result =
          controller.authorize(AutonomyOperation.gitCommit) as RequiresApproval;
      final requested = auditLog.entries
          .where((e) => e.type == AuditEntryType.approvalRequested)
          .single;
      expect(requested.metadata?['runId'], 'run-42');
      controller.resolveApproval(result.request, true, correlationId: 'corr-9');
      final granted = auditLog.entries
          .where((e) => e.type == AuditEntryType.operationApproved)
          .single;
      expect(granted.metadata?['runId'], 'run-42');
      expect(granted.metadata?['correlationId'], 'corr-9');
    });

    test('budget exhaustion entries carry trace metadata', () {
      final auditLog = AuditLog();
      final controller = AutonomyRunController(
        settings: const AutonomySettings(
          mode: AutonomyMode.assist,
          editableOperations: {AutonomyOperation.taskPlanning},
          operationPolicies: {
            AutonomyOperation.taskPlanning: ApprovalPolicy.notRequired,
          },
          budget: AutonomyBudget(
            maxTasksPerRun: 10,
            maxStepsPerTask: 12,
            maxFixAttempts: 2,
            maxRunMinutes: 0,
          ),
        ),
        auditLog: auditLog,
        runId: 'run-42',
      );
      controller.start();
      expect(
        controller.authorize(AutonomyOperation.taskPlanning),
        isA<Blocked>(),
      );
      final blocked = auditLog.entries
          .where((e) => e.type == AuditEntryType.operationBlocked)
          .single;
      expect(blocked.metadata?['runId'], 'run-42');
      final exceeded = auditLog.entries
          .where((e) => e.type == AuditEntryType.budgetExceeded)
          .single;
      expect(exceeded.metadata?['runId'], 'run-42');
    });
  });
}
