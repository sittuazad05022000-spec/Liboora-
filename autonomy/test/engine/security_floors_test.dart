import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('SecurityFloors', () {
    test('security floor operations are correctly identified', () {
      expect(
          SecurityFloors.isFloorOperation(AutonomyOperation.forcePush), true);
      expect(SecurityFloors.isFloorOperation(AutonomyOperation.secretAccess),
          true);
      expect(SecurityFloors.isFloorOperation(AutonomyOperation.auditDisabling),
          true);
      expect(SecurityFloors.isFloorOperation(AutonomyOperation.approvalBypass),
          true);
    });

    test('non-floor operations return false', () {
      expect(SecurityFloors.isFloorOperation(AutonomyOperation.taskExecution),
          false);
      expect(
          SecurityFloors.isFloorOperation(AutonomyOperation.gitCommit), false);
      expect(
          SecurityFloors.isFloorOperation(AutonomyOperation.prCreation), false);
    });

    test('check blocks all floor operations', () {
      for (final op in [
        AutonomyOperation.forcePush,
        AutonomyOperation.secretAccess,
        AutonomyOperation.auditDisabling,
        AutonomyOperation.approvalBypass,
      ]) {
        final result = SecurityFloors.check(op);
        expect(result, isA<Blocked>());
        expect((result as Blocked).operation, op);
        expect(result.reason, contains('Security floor'));
      }
    });

    test('check allows non-floor operations', () {
      for (final op in AutonomyOperation.values) {
        if (!SecurityFloors.isFloorOperation(op)) {
          final result = SecurityFloors.check(op);
          expect(result, isA<Allowed>());
          expect((result as Allowed).operation, op);
        }
      }
    });

    test('operations set contains exactly 4 operations', () {
      expect(SecurityFloors.operations.length, 4);
      expect(SecurityFloors.operations, contains(AutonomyOperation.forcePush));
      expect(
          SecurityFloors.operations, contains(AutonomyOperation.secretAccess));
      expect(SecurityFloors.operations,
          contains(AutonomyOperation.auditDisabling));
      expect(SecurityFloors.operations,
          contains(AutonomyOperation.approvalBypass));
    });
  });

  group('AutonomyOperation', () {
    test('isEditable identifies 10 editable operations', () {
      final editable =
          AutonomyOperation.values.where((o) => o.isEditable).toList();
      expect(editable.length, 10);
      expect(editable, contains(AutonomyOperation.taskPlanning));
      expect(editable, contains(AutonomyOperation.taskExecution));
      expect(editable, contains(AutonomyOperation.autoContinue));
      expect(editable, contains(AutonomyOperation.codeModification));
      expect(editable, contains(AutonomyOperation.bugFixing));
      expect(editable, contains(AutonomyOperation.testExecution));
      expect(editable, contains(AutonomyOperation.architectureReview));
      expect(editable, contains(AutonomyOperation.documentationUpdates));
      expect(editable, contains(AutonomyOperation.gitCommit));
      expect(editable, contains(AutonomyOperation.prCreation));
    });

    test('isHardApproval identifies 4 hard-approval operations', () {
      final hardApproval =
          AutonomyOperation.values.where((o) => o.isHardApproval).toList();
      expect(hardApproval.length, 4);
      expect(hardApproval, contains(AutonomyOperation.gitPush));
      expect(hardApproval, contains(AutonomyOperation.prMerging));
      expect(hardApproval, contains(AutonomyOperation.productionDeployment));
      expect(hardApproval, contains(AutonomyOperation.externalActions));
    });

    test('isSecurityFloor identifies 4 security-floor operations', () {
      final floors =
          AutonomyOperation.values.where((o) => o.isSecurityFloor).toList();
      expect(floors.length, 4);
    });

    test('operation categories are mutually exclusive', () {
      for (final op in AutonomyOperation.values) {
        final isEditable = op.isEditable;
        final isHardApproval = op.isHardApproval;
        final isSecurityFloor = op.isSecurityFloor;
        final count = [isEditable, isHardApproval, isSecurityFloor]
            .where((x) => x)
            .length;
        expect(count, 1,
            reason: '${op.name} should be in exactly one category');
      }
    });
  });
}
