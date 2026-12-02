import 'autonomy_operation.dart';

sealed class AuthorizationResult {
  const AuthorizationResult();
}

final class Allowed extends AuthorizationResult {
  final AutonomyOperation operation;
  const Allowed(this.operation);
}

final class Blocked extends AuthorizationResult {
  final AutonomyOperation operation;
  final String reason;
  const Blocked(this.operation, this.reason);
}

final class RequiresApproval extends AuthorizationResult {
  final AutonomyOperation operation;
  final ApprovalRequest request;
  const RequiresApproval(this.operation, this.request);
}

class ApprovalRequest {
  final AutonomyOperation operation;
  final String reason;
  final DateTime requestedAt;
  final String? requestedBy;

  const ApprovalRequest({
    required this.operation,
    required this.reason,
    required this.requestedAt,
    this.requestedBy,
  });

  Map<String, dynamic> toJson() => {
        'operation': operation.name,
        'reason': reason,
        'requestedAt': requestedAt.toIso8601String(),
        'requestedBy': requestedBy,
      };

  factory ApprovalRequest.fromJson(Map<String, dynamic> json) {
    final opName = json['operation'] as String?;
    final operation = AutonomyOperation.values.firstWhere(
      (o) => o.name == opName,
      orElse: () => throw FormatException('Unknown operation: $opName'),
    );
    return ApprovalRequest(
      operation: operation,
      reason: json['reason'] as String? ?? 'Approval required',
      requestedAt: json['requestedAt'] != null
          ? DateTime.parse(json['requestedAt'] as String)
          : DateTime.now(),
      requestedBy: json['requestedBy'] as String?,
    );
  }
}
