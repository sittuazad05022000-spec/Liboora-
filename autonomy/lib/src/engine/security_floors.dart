import '../models/autonomy_operation.dart';
import '../models/authorization_result.dart';

class SecurityFloors {
  SecurityFloors._();

  static const Set<AutonomyOperation> operations = {
    AutonomyOperation.forcePush,
    AutonomyOperation.secretAccess,
    AutonomyOperation.auditDisabling,
    AutonomyOperation.approvalBypass,
  };

  static bool isFloorOperation(AutonomyOperation operation) {
    return operations.contains(operation);
  }

  static AuthorizationResult check(AutonomyOperation operation) {
    if (isFloorOperation(operation)) {
      return Blocked(
        operation,
        'Security floor operations are always blocked and cannot be authorized.',
      );
    }
    return Allowed(operation);
  }
}
