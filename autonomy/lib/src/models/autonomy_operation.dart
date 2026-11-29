enum AutonomyOperation {
  taskPlanning,
  taskExecution,
  autoContinue,
  codeModification,
  bugFixing,
  testExecution,
  architectureReview,
  documentationUpdates,
  gitCommit,
  prCreation,
  gitPush,
  prMerging,
  productionDeployment,
  externalActions,
  forcePush,
  secretAccess,
  auditDisabling,
  approvalBypass;

  bool get isEditable {
    switch (this) {
      case AutonomyOperation.taskPlanning:
      case AutonomyOperation.taskExecution:
      case AutonomyOperation.autoContinue:
      case AutonomyOperation.codeModification:
      case AutonomyOperation.bugFixing:
      case AutonomyOperation.testExecution:
      case AutonomyOperation.architectureReview:
      case AutonomyOperation.documentationUpdates:
      case AutonomyOperation.gitCommit:
      case AutonomyOperation.prCreation:
        return true;
      case AutonomyOperation.gitPush:
      case AutonomyOperation.prMerging:
      case AutonomyOperation.productionDeployment:
      case AutonomyOperation.externalActions:
      case AutonomyOperation.forcePush:
      case AutonomyOperation.secretAccess:
      case AutonomyOperation.auditDisabling:
      case AutonomyOperation.approvalBypass:
        return false;
    }
  }

  bool get isHardApproval {
    switch (this) {
      case AutonomyOperation.gitPush:
      case AutonomyOperation.prMerging:
      case AutonomyOperation.productionDeployment:
      case AutonomyOperation.externalActions:
        return true;
      default:
        return false;
    }
  }

  bool get isSecurityFloor {
    switch (this) {
      case AutonomyOperation.forcePush:
      case AutonomyOperation.secretAccess:
      case AutonomyOperation.auditDisabling:
      case AutonomyOperation.approvalBypass:
        return true;
      default:
        return false;
    }
  }

  String get displayName {
    switch (this) {
      case AutonomyOperation.taskPlanning:
        return 'Task Planning';
      case AutonomyOperation.taskExecution:
        return 'Task Execution';
      case AutonomyOperation.autoContinue:
        return 'Auto Continue';
      case AutonomyOperation.codeModification:
        return 'Code Modification';
      case AutonomyOperation.bugFixing:
        return 'Bug Fixing';
      case AutonomyOperation.testExecution:
        return 'Test Execution';
      case AutonomyOperation.architectureReview:
        return 'Architecture Review';
      case AutonomyOperation.documentationUpdates:
        return 'Documentation Updates';
      case AutonomyOperation.gitCommit:
        return 'Git Commit';
      case AutonomyOperation.prCreation:
        return 'PR Creation';
      case AutonomyOperation.gitPush:
        return 'Git Push';
      case AutonomyOperation.prMerging:
        return 'PR Merging';
      case AutonomyOperation.productionDeployment:
        return 'Production Deployment';
      case AutonomyOperation.externalActions:
        return 'External Actions';
      case AutonomyOperation.forcePush:
        return 'Force Push';
      case AutonomyOperation.secretAccess:
        return 'Secret Access';
      case AutonomyOperation.auditDisabling:
        return 'Audit Disabling';
      case AutonomyOperation.approvalBypass:
        return 'Approval Bypass';
    }
  }
}
