import '../audit/audit_log.dart';
import '../models/autonomy_budget.dart';

class BudgetTracker {
  final AutonomyBudget budget;
  final AuditLog? auditLog;
  final DateTime Function() _clock;
  final DateTime _startedAt;
  var _tasksStarted = 0;
  var _stepsInCurrentTask = 0;
  var _fixAttemptsInCurrentTask = 0;
  var _isTaskOpen = false;

  BudgetTracker({
    required this.budget,
    this.auditLog,
    DateTime Function()? clock,
  })  : _clock = clock ?? DateTime.now,
        _startedAt = (clock ?? DateTime.now)();

  int get tasksStarted => _tasksStarted;
  int get stepsInCurrentTask => _stepsInCurrentTask;
  int get fixAttemptsInCurrentTask => _fixAttemptsInCurrentTask;
  bool get isTaskOpen => _isTaskOpen;
  Duration get elapsed => _clock().difference(_startedAt);

  bool get isTimeExhausted => elapsed.inMinutes >= budget.maxRunMinutes;

  bool get canBeginTask =>
      !_isTaskOpen && _tasksStarted < budget.maxTasksPerRun && !isTimeExhausted;

  bool get canRecordStep =>
      _isTaskOpen &&
      _stepsInCurrentTask < budget.maxStepsPerTask &&
      !isTimeExhausted;

  bool get canRecordFixAttempt =>
      _isTaskOpen &&
      _fixAttemptsInCurrentTask < budget.maxFixAttempts &&
      !isTimeExhausted;

  bool beginTask() {
    if (_isTaskOpen) {
      throw StateError('A task is already open');
    }
    if (_tasksStarted >= budget.maxTasksPerRun) {
      _recordExceeded('tasks', _tasksStarted, budget.maxTasksPerRun);
      return false;
    }
    if (isTimeExhausted) {
      _recordExceeded('runMinutes', elapsed.inMinutes, budget.maxRunMinutes);
      return false;
    }
    _tasksStarted++;
    _isTaskOpen = true;
    _stepsInCurrentTask = 0;
    _fixAttemptsInCurrentTask = 0;
    return true;
  }

  bool endTask() {
    if (!_isTaskOpen) {
      throw StateError('No task is open');
    }
    _isTaskOpen = false;
    return true;
  }

  bool recordStep() {
    if (!_isTaskOpen) {
      throw StateError('No task is open');
    }
    if (_stepsInCurrentTask >= budget.maxStepsPerTask) {
      _recordExceeded('steps', _stepsInCurrentTask, budget.maxStepsPerTask);
      return false;
    }
    if (isTimeExhausted) {
      _recordExceeded('runMinutes', elapsed.inMinutes, budget.maxRunMinutes);
      return false;
    }
    _stepsInCurrentTask++;
    return true;
  }

  bool recordFixAttempt() {
    if (!_isTaskOpen) {
      throw StateError('No task is open');
    }
    if (_fixAttemptsInCurrentTask >= budget.maxFixAttempts) {
      _recordExceeded(
          'fixAttempts', _fixAttemptsInCurrentTask, budget.maxFixAttempts);
      return false;
    }
    if (isTimeExhausted) {
      _recordExceeded('runMinutes', elapsed.inMinutes, budget.maxRunMinutes);
      return false;
    }
    _fixAttemptsInCurrentTask++;
    return true;
  }

  void _recordExceeded(String budgetType, int current, int max) {
    auditLog?.recordBudgetExceeded(budgetType, current, max);
  }
}
