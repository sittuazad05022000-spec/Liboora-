import '../audit/audit_log.dart';
import '../models/autonomy_operation.dart';
import '../models/autonomy_settings.dart';
import '../models/authorization_result.dart';
import 'approval_engine.dart';
import 'budget_tracker.dart';

enum ApprovalResolution { granted, denied }

class AutonomyRunController {
  final AutonomySettings settings;
  final AuditLog? auditLog;
  final void Function(String record)? onRunRecord;
  final String? runId;
  final ApprovalEngine _engine;
  final DateTime Function() _clock;
  final Set<ApprovalRequest> _issuedRequests = {};
  BudgetTracker? _budget;
  var _isRunning = false;

  AutonomyRunController({
    required this.settings,
    ApprovalEngine? engine,
    this.auditLog,
    this.onRunRecord,
    this.runId,
    DateTime Function()? clock,
  })  : _engine = engine ?? const ApprovalEngine(),
        _clock = clock ?? DateTime.now;

  bool get isRunning => _isRunning;

  BudgetTracker get budget {
    final current = _budget;
    if (current == null) {
      throw StateError('Run not started');
    }
    return current;
  }

  void start() {
    if (_isRunning) {
      throw StateError('Run already started');
    }
    _isRunning = true;
    _budget = BudgetTracker(
      budget: settings.budget,
      auditLog: auditLog,
      clock: _clock,
    );
    _record('run:start');
  }

  void end() {
    if (!_isRunning) {
      throw StateError('Run not started');
    }
    _isRunning = false;
    _budget = null;
    _issuedRequests.clear();
    _record('run:end');
  }

  AuthorizationResult authorize(
    AutonomyOperation operation, {
    String? correlationId,
  }) {
    if (!_isRunning) {
      throw StateError('Run not started');
    }
    final tracker = _budget!;
    final metadata = _traceMetadata(correlationId);
    if (tracker.isTimeExhausted) {
      auditLog?.recordBudgetExceeded(
        'runMinutes',
        tracker.elapsed.inMinutes,
        settings.budget.maxRunMinutes,
        metadata: metadata,
      );
      auditLog?.recordOperationBlocked(
        operation.name,
        'Run budget exhausted: maxRunMinutes',
        metadata: metadata,
      );
      _record('${operation.name}:blocked');
      return Blocked(operation, 'Run budget exhausted: maxRunMinutes');
    }
    final result = _engine.evaluate(
      operation,
      settings,
      isExplicitlyStartedRun: true,
    );
    switch (result) {
      case final Allowed allowed:
        auditLog?.recordOperationApproved(
          allowed.operation.name,
          'authorized in run',
          metadata: metadata,
        );
        _record('${allowed.operation.name}:allowed');
      case final Blocked blocked:
        auditLog?.recordOperationBlocked(blocked.operation.name, blocked.reason,
            metadata: metadata);
        _record('${blocked.operation.name}:blocked');
      case final RequiresApproval requiresApproval:
        _issuedRequests.add(requiresApproval.request);
        auditLog?.recordApprovalRequested(
          requiresApproval.operation.name,
          requiresApproval.request.reason,
          metadata: metadata,
        );
        _record('${requiresApproval.operation.name}:approvalRequested');
    }
    return result;
  }

  bool beginTask() {
    _requireRunning();
    return _budget!.beginTask();
  }

  bool endTask() {
    _requireRunning();
    return _budget!.endTask();
  }

  bool recordStep() {
    _requireRunning();
    return _budget!.recordStep();
  }

  bool recordFixAttempt() {
    _requireRunning();
    return _budget!.recordFixAttempt();
  }

  ApprovalResolution resolveApproval(
    ApprovalRequest request,
    bool approved, {
    String? correlationId,
  }) {
    if (!_isRunning) {
      throw StateError('Run not started');
    }
    if (!_issuedRequests.contains(request)) {
      throw StateError(
        'Approval request was not issued during the current run',
      );
    }
    final metadata = _traceMetadata(correlationId);
    if (approved) {
      auditLog?.recordOperationApproved(
        request.operation.name,
        'approval granted',
        metadata: metadata,
      );
      _record('${request.operation.name}:approvalGranted');
      return ApprovalResolution.granted;
    }
    auditLog?.recordOperationBlocked(
      request.operation.name,
      'approval denied',
      metadata: metadata,
    );
    _record('${request.operation.name}:approvalDenied');
    return ApprovalResolution.denied;
  }

  void _requireRunning() {
    if (!_isRunning) {
      throw StateError('Run not started');
    }
  }

  Map<String, dynamic>? _traceMetadata(String? correlationId) {
    if (runId == null && correlationId == null) {
      return null;
    }
    return {
      if (runId != null) 'runId': runId,
      if (correlationId != null) 'correlationId': correlationId,
    };
  }

  void _record(String record) {
    final id = runId;
    onRunRecord?.call(id == null ? record : '$id:$record');
  }
}
