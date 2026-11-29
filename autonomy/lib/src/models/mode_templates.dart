import 'autonomy_budget.dart';
import 'autonomy_enums.dart';
import 'autonomy_operation.dart';
import 'autonomy_settings.dart';

class ModeTemplates {
  ModeTemplates._();

  static const Set<AutonomyOperation> manual = {
    AutonomyOperation.taskExecution,
  };

  static const Set<AutonomyOperation> assist = {
    AutonomyOperation.taskExecution,
    AutonomyOperation.taskPlanning,
    AutonomyOperation.codeModification,
    AutonomyOperation.bugFixing,
    AutonomyOperation.testExecution,
    AutonomyOperation.documentationUpdates,
  };

  static const Set<AutonomyOperation> semiAutonomous = {
    AutonomyOperation.taskExecution,
    AutonomyOperation.taskPlanning,
    AutonomyOperation.codeModification,
    AutonomyOperation.bugFixing,
    AutonomyOperation.testExecution,
    AutonomyOperation.documentationUpdates,
    AutonomyOperation.autoContinue,
    AutonomyOperation.architectureReview,
  };

  static const Set<AutonomyOperation> fullyAutonomous = {
    AutonomyOperation.taskExecution,
    AutonomyOperation.taskPlanning,
    AutonomyOperation.codeModification,
    AutonomyOperation.bugFixing,
    AutonomyOperation.testExecution,
    AutonomyOperation.documentationUpdates,
    AutonomyOperation.autoContinue,
    AutonomyOperation.architectureReview,
    AutonomyOperation.gitCommit,
  };

  static const Set<AutonomyOperation> unrestricted = {
    AutonomyOperation.taskExecution,
    AutonomyOperation.taskPlanning,
    AutonomyOperation.codeModification,
    AutonomyOperation.bugFixing,
    AutonomyOperation.testExecution,
    AutonomyOperation.documentationUpdates,
    AutonomyOperation.autoContinue,
    AutonomyOperation.architectureReview,
    AutonomyOperation.gitCommit,
    AutonomyOperation.prCreation,
  };

  static Set<AutonomyOperation> forMode(AutonomyMode mode) {
    switch (mode) {
      case AutonomyMode.manual:
        return manual;
      case AutonomyMode.assist:
        return assist;
      case AutonomyMode.semiAutonomous:
        return semiAutonomous;
      case AutonomyMode.fullyAutonomous:
        return fullyAutonomous;
      case AutonomyMode.unrestricted:
        return unrestricted;
    }
  }

  static Map<AutonomyOperation, ApprovalPolicy> defaultPoliciesForMode(
    AutonomyMode mode,
  ) {
    final ops = forMode(mode);
    final policies = <AutonomyOperation, ApprovalPolicy>{};
    for (final op in AutonomyOperation.values) {
      if (ops.contains(op)) {
        policies[op] = ApprovalPolicy.notRequired;
      } else {
        policies[op] = ApprovalPolicy.requireApproval;
      }
    }
    return policies;
  }

  static AutonomySettings createSettingsForMode(AutonomyMode mode) {
    return AutonomySettings(
      mode: mode,
      editableOperations: forMode(mode),
      operationPolicies: defaultPoliciesForMode(mode),
      budget: const AutonomyBudget(),
      isImmutableSettings: false,
    );
  }
}
