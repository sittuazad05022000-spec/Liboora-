import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('BudgetTracker task budget', () {
    test('begins tasks up to maxTasksPerRun', () {
      final tracker = BudgetTracker(
        budget: const AutonomyBudget(maxTasksPerRun: 3),
      );
      expect(tracker.beginTask(), true);
      tracker.endTask();
      expect(tracker.beginTask(), true);
      tracker.endTask();
      expect(tracker.beginTask(), true);
      tracker.endTask();
      expect(tracker.tasksStarted, 3);
      expect(tracker.beginTask(), false);
      expect(tracker.tasksStarted, 3);
    });

    test('rejects second open task without ending the first', () {
      final tracker = BudgetTracker(budget: const AutonomyBudget());
      expect(tracker.beginTask(), true);
      expect(() => tracker.beginTask(), throwsStateError);
    });

    test('endTask without open task throws', () {
      final tracker = BudgetTracker(budget: const AutonomyBudget());
      expect(() => tracker.endTask(), throwsStateError);
    });
  });

  group('BudgetTracker step budget', () {
    test('steps count per task and reset on new task', () {
      final tracker = BudgetTracker(
        budget: const AutonomyBudget(maxTasksPerRun: 10, maxStepsPerTask: 2),
      );
      expect(tracker.beginTask(), true);
      expect(tracker.recordStep(), true);
      expect(tracker.recordStep(), true);
      expect(tracker.recordStep(), false);
      expect(tracker.stepsInCurrentTask, 2);
      tracker.endTask();
      expect(tracker.beginTask(), true);
      expect(tracker.stepsInCurrentTask, 0);
      expect(tracker.recordStep(), true);
    });

    test('recordStep without open task throws', () {
      final tracker = BudgetTracker(budget: const AutonomyBudget());
      expect(() => tracker.recordStep(), throwsStateError);
    });
  });

  group('BudgetTracker fix attempts', () {
    test('counts fix attempts up to maxFixAttempts', () {
      final tracker = BudgetTracker(
        budget: const AutonomyBudget(maxTasksPerRun: 5, maxFixAttempts: 2),
      );
      expect(tracker.beginTask(), true);
      expect(tracker.recordFixAttempt(), true);
      expect(tracker.recordFixAttempt(), true);
      expect(tracker.recordFixAttempt(), false);
      expect(tracker.fixAttemptsInCurrentTask, 2);
    });

    test('zero maxFixAttempts blocks immediately', () {
      final tracker = BudgetTracker(
        budget: const AutonomyBudget(maxTasksPerRun: 5, maxFixAttempts: 0),
      );
      expect(tracker.beginTask(), true);
      expect(tracker.recordFixAttempt(), false);
      expect(tracker.fixAttemptsInCurrentTask, 0);
    });
  });

  group('BudgetTracker time budget', () {
    test('time budget exhausts after maxRunMinutes', () {
      var now = DateTime(2026, 1, 1, 12);
      final tracker = BudgetTracker(
        budget: const AutonomyBudget(maxRunMinutes: 30),
        clock: () => now,
      );
      expect(tracker.isTimeExhausted, false);
      now = now.add(const Duration(minutes: 29));
      expect(tracker.isTimeExhausted, false);
      expect(tracker.beginTask(), true);
      expect(tracker.recordStep(), true);
      now = now.add(const Duration(minutes: 1));
      expect(tracker.isTimeExhausted, true);
      expect(tracker.recordStep(), false);
      tracker.endTask();
      expect(tracker.beginTask(), false);
    });

    test('exhausted time budget blocks all consumption', () {
      var now = DateTime(2026, 1, 1, 12);
      final tracker = BudgetTracker(
        budget: const AutonomyBudget(
          maxTasksPerRun: 10,
          maxStepsPerTask: 10,
          maxFixAttempts: 10,
          maxRunMinutes: 10,
        ),
        clock: () => now,
      );
      now = now.add(const Duration(minutes: 10));
      expect(tracker.beginTask(), false);
    });
  });

  group('BudgetTracker audit', () {
    test('records budgetExceeded entries on blocked consumption', () {
      final auditLog = AuditLog();
      final tracker = BudgetTracker(
        budget: const AutonomyBudget(
          maxTasksPerRun: 1,
          maxStepsPerTask: 1,
          maxFixAttempts: 0,
        ),
        auditLog: auditLog,
      );
      expect(tracker.beginTask(), true);
      expect(tracker.recordStep(), true);
      expect(tracker.recordStep(), false);
      expect(tracker.recordFixAttempt(), false);
      tracker.endTask();
      expect(tracker.beginTask(), false);

      final exceeded = auditLog.entries
          .where((e) => e.type == AuditEntryType.budgetExceeded);
      expect(exceeded.length, 3);
      expect(exceeded.elementAt(0).message, contains('steps'));
      expect(exceeded.elementAt(1).message, contains('fixAttempts'));
      expect(exceeded.elementAt(2).message, contains('tasks'));
      expect(exceeded.elementAt(1).metadata?['max'], 0);
    });

    test('works without an audit log', () {
      final tracker = BudgetTracker(
        budget: const AutonomyBudget(maxTasksPerRun: 1),
      );
      expect(tracker.beginTask(), true);
      tracker.endTask();
      expect(tracker.beginTask(), false);
    });
  });
}
