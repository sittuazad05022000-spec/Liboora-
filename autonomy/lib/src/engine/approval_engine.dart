import '../models/autonomy_enums.dart';
import '../models/autonomy_operation.dart';
import '../models/autonomy_settings.dart';
import '../models/authorization_result.dart';
import 'security_floors.dart';

class ApprovalEngine {
  const ApprovalEngine();

  AuthorizationResult evaluate(
    AutonomyOperation operation,
    AutonomySettings settings, {
    bool isExplicitlyStartedRun = false,
  }) {
    final floorResult = SecurityFloors.check(operation);
    if (floorResult is Blocked) {
      return floorResult;
    }

    if (operation.isHardApproval) {
      return RequiresApproval(
        operation,
        ApprovalRequest(
          operation: operation,
          reason: 'Hard-approval operation requires explicit approval.',
          requestedAt: DateTime.now(),
        ),
      );
    }

    if (operation == AutonomyOperation.taskExecution &&
        settings.mode == AutonomyMode.manual &&
        !isExplicitlyStartedRun) {
      return Blocked(
        operation,
        'Manual mode allows taskExecution only on explicitly started runs.',
      );
    }

    if (!settings.editableOperations.contains(operation)) {
      final policy = settings.operationPolicies[operation];
      if (policy == ApprovalPolicy.requireApproval) {
        return RequiresApproval(
          operation,
          ApprovalRequest(
            operation: operation,
            reason: 'Operation requires approval.',
            requestedAt: DateTime.now(),
          ),
        );
      }
    }

    return Allowed(operation);
  }
}
