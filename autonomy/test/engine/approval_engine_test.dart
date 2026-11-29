import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  const engine = ApprovalEngine();

  group('ApprovalEngine', () {
    test('security floors are always blocked first', () {
      for (final op in [
        AutonomyOperation.forcePush,
        AutonomyOperation.secretAccess,
        AutonomyOperation.auditDisabling,
        AutonomyOperation.approvalBypass,
      ]) {
        final settings =
            ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted);
        final result = engine.evaluate(op, settings);
        expect(result, isA<Blocked>());
      }
    });

    test('hard-approval operations require approval regardless of mode', () {
      for (final op in [
        AutonomyOperation.gitPush,
        AutonomyOperation.prMerging,
        AutonomyOperation.productionDeployment,
        AutonomyOperation.externalActions,
      ]) {
        final settings =
            ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted);
        final result = engine.evaluate(op, settings);
        expect(result, isA<RequiresApproval>());
        expect((result as RequiresApproval).operation, op);
      }
    });

    test('manual mode blocks taskExecution when not explicitly started', () {
      final settings = ModeTemplates.createSettingsForMode(AutonomyMode.manual);
      final result = engine.evaluate(
        AutonomyOperation.taskExecution,
        settings,
        isExplicitlyStartedRun: false,
      );
      expect(result, isA<Blocked>());
      expect((result as Blocked).reason, contains('explicitly started'));
    });

    test('manual mode allows taskExecution when explicitly started', () {
      final settings = ModeTemplates.createSettingsForMode(AutonomyMode.manual);
      final result = engine.evaluate(
        AutonomyOperation.taskExecution,
        settings,
        isExplicitlyStartedRun: true,
      );
      expect(result, isA<Allowed>());
    });

    test('non-editable operations require approval', () {
      final settings = ModeTemplates.createSettingsForMode(AutonomyMode.assist);
      final result = engine.evaluate(AutonomyOperation.gitPush, settings);
      expect(result, isA<RequiresApproval>());
    });

    test('editable operations are allowed in unrestricted mode', () {
      final settings =
          ModeTemplates.createSettingsForMode(AutonomyMode.unrestricted);
      for (final op in AutonomyOperation.values
          .where((o) => o.isEditable && !o.isHardApproval)) {
        final result = engine.evaluate(op, settings);
        expect(result, isA<Allowed>(), reason: '${op.name} should be allowed');
      }
    });

    test('all modes allow their editable operations', () {
      for (final mode in AutonomyMode.values) {
        final settings = ModeTemplates.createSettingsForMode(mode);
        final expectedOps = ModeTemplates.forMode(mode);
        for (final op in expectedOps) {
          if (!op.isHardApproval && !op.isSecurityFloor) {
            final result =
                engine.evaluate(op, settings, isExplicitlyStartedRun: true);
            expect(result, isA<Allowed>(),
                reason: '${mode.name}: ${op.name} should be allowed');
          }
        }
      }
    });
  });

  group('AuthorizationResult subclasses', () {
    test('Allowed contains operation', () {
      const allowed = Allowed(AutonomyOperation.taskExecution);
      expect(allowed.operation, AutonomyOperation.taskExecution);
    });

    test('Blocked contains operation and reason', () {
      const blocked = Blocked(AutonomyOperation.forcePush, 'Security floor');
      expect(blocked.operation, AutonomyOperation.forcePush);
      expect(blocked.reason, 'Security floor');
    });

    test('RequiresApproval contains operation and request', () {
      final request = ApprovalRequest(
        operation: AutonomyOperation.gitPush,
        reason: 'Needs approval',
        requestedAt: DateTime.now(),
      );
      final requiresApproval =
          RequiresApproval(AutonomyOperation.gitPush, request);
      expect(requiresApproval.operation, AutonomyOperation.gitPush);
      expect(requiresApproval.request, request);
    });

    test('ApprovalRequest serializes correctly', () {
      final request = ApprovalRequest(
        operation: AutonomyOperation.prMerging,
        reason: 'Test reason',
        requestedAt: DateTime(2024, 1, 1),
        requestedBy: 'tester',
      );
      final json = request.toJson();
      expect(json['operation'], 'prMerging');
      expect(json['reason'], 'Test reason');
      expect(json['requestedBy'], 'tester');
      final restored = ApprovalRequest.fromJson(json);
      expect(restored.operation, AutonomyOperation.prMerging);
      expect(restored.reason, 'Test reason');
    });
  });
}
