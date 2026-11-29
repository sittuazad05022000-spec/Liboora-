enum AutonomyMode {
  manual,
  assist,
  semiAutonomous,
  fullyAutonomous,
  unrestricted;

  String get displayName {
    switch (this) {
      case AutonomyMode.manual:
        return 'Manual';
      case AutonomyMode.assist:
        return 'Assist';
      case AutonomyMode.semiAutonomous:
        return 'Semi-autonomous';
      case AutonomyMode.fullyAutonomous:
        return 'Fully autonomous';
      case AutonomyMode.unrestricted:
        return 'Unrestricted';
    }
  }
}

enum ApprovalPolicy {
  notRequired,
  requireApproval;

  String get displayName {
    switch (this) {
      case ApprovalPolicy.notRequired:
        return 'Not required';
      case ApprovalPolicy.requireApproval:
        return 'Requires approval';
    }
  }
}

enum AuthorizationDecision {
  allowed,
  blocked,
  requiresApproval;

  String get displayName {
    switch (this) {
      case AuthorizationDecision.allowed:
        return 'Allowed';
      case AuthorizationDecision.blocked:
        return 'Blocked';
      case AuthorizationDecision.requiresApproval:
        return 'Requires approval';
    }
  }
}
