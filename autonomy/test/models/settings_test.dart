import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('AutonomySettings', () {
    test('defaults creates valid settings', () {
      final settings = AutonomySettings.defaults();
      expect(settings.mode, AutonomyMode.manual);
      expect(settings.editableOperations,
          contains(AutonomyOperation.taskExecution));
      expect(settings.budget.maxTasksPerRun, 10);
      expect(settings.budget.maxStepsPerTask, 12);
      expect(settings.budget.maxFixAttempts, 2);
      expect(settings.budget.maxRunMinutes, 60);
      expect(settings.isImmutableSettings, false);
    });

    test('copyWith preserves unchanged values', () {
      final settings = AutonomySettings.defaults();
      final modified = settings.copyWith(mode: AutonomyMode.assist);
      expect(modified.mode, AutonomyMode.assist);
      expect(modified.editableOperations, settings.editableOperations);
      expect(modified.budget, settings.budget);
    });

    test('equality works correctly', () {
      final a = AutonomySettings.defaults();
      final b = AutonomySettings.defaults();
      expect(a, equals(b));
    });

    test('toJson and fromJson roundtrip', () {
      final original = AutonomySettings(
        mode: AutonomyMode.fullyAutonomous,
        editableOperations: ModeTemplates.fullyAutonomous,
        operationPolicies:
            ModeTemplates.defaultPoliciesForMode(AutonomyMode.fullyAutonomous),
        budget: const AutonomyBudget(
          maxTasksPerRun: 50,
          maxStepsPerTask: 100,
          maxFixAttempts: 5,
          maxRunMinutes: 120,
        ),
        isImmutableSettings: false,
      );
      final json = original.toJson();
      final restored = AutonomySettings.fromJson(json);
      expect(restored.mode, original.mode);
      expect(restored.budget.maxTasksPerRun, original.budget.maxTasksPerRun);
      expect(restored.budget.maxStepsPerTask, original.budget.maxStepsPerTask);
      expect(restored.budget.maxFixAttempts, original.budget.maxFixAttempts);
      expect(restored.budget.maxRunMinutes, original.budget.maxRunMinutes);
    });
  });

  group('AutonomyBudget', () {
    test('default values are correct', () {
      const budget = AutonomyBudget();
      expect(budget.maxTasksPerRun, 10);
      expect(budget.maxStepsPerTask, 12);
      expect(budget.maxFixAttempts, 2);
      expect(budget.maxRunMinutes, 60);
    });

    test('copyWith works', () {
      const budget = AutonomyBudget();
      final modified = budget.copyWith(maxTasksPerRun: 100);
      expect(modified.maxTasksPerRun, 100);
      expect(modified.maxStepsPerTask, budget.maxStepsPerTask);
    });

    test('equality works', () {
      const a = AutonomyBudget();
      const b = AutonomyBudget();
      expect(a, equals(b));
    });

    test('toJson and fromJson roundtrip', () {
      const budget = AutonomyBudget(
        maxTasksPerRun: 500,
        maxStepsPerTask: 200,
        maxFixAttempts: 3,
        maxRunMinutes: 300,
      );
      final json = budget.toJson();
      final restored = AutonomyBudget.fromJson(json);
      expect(restored, equals(budget));
    });

    test('fromJson tolerates integral doubles (Phase 8)', () {
      final budget = AutonomyBudget.fromJson(const {
        'maxTasksPerRun': 500.0,
        'maxStepsPerTask': 200.0,
        'maxFixAttempts': 3.0,
        'maxRunMinutes': 300.0,
      });
      expect(
          budget,
          equals(const AutonomyBudget(
            maxTasksPerRun: 500,
            maxStepsPerTask: 200,
            maxFixAttempts: 3,
            maxRunMinutes: 300,
          )));
    });

    test('fromJson falls back to defaults for non-numeric values (Phase 8)',
        () {
      final budget = AutonomyBudget.fromJson(const {
        'maxTasksPerRun': 'lots',
        'maxRunMinutes': null,
      });
      expect(budget.maxTasksPerRun, 10);
      expect(budget.maxRunMinutes, 60);
    });
  });

  group('ModeTemplates', () {
    test('manual mode has only taskExecution', () {
      expect(ModeTemplates.manual, {AutonomyOperation.taskExecution});
    });

    test('assist mode has 6 operations', () {
      expect(ModeTemplates.assist.length, 6);
      expect(ModeTemplates.assist, contains(AutonomyOperation.taskExecution));
      expect(ModeTemplates.assist, contains(AutonomyOperation.taskPlanning));
      expect(
          ModeTemplates.assist, contains(AutonomyOperation.codeModification));
      expect(ModeTemplates.assist, contains(AutonomyOperation.bugFixing));
      expect(ModeTemplates.assist, contains(AutonomyOperation.testExecution));
      expect(ModeTemplates.assist,
          contains(AutonomyOperation.documentationUpdates));
    });

    test(
        'semiAutonomous mode has assist plus autoContinue and architectureReview',
        () {
      expect(ModeTemplates.semiAutonomous.length, 8);
      expect(ModeTemplates.semiAutonomous,
          contains(AutonomyOperation.autoContinue));
      expect(ModeTemplates.semiAutonomous,
          contains(AutonomyOperation.architectureReview));
    });

    test('fullyAutonomous mode has semiAutonomous plus gitCommit', () {
      expect(ModeTemplates.fullyAutonomous.length, 9);
      expect(
          ModeTemplates.fullyAutonomous, contains(AutonomyOperation.gitCommit));
    });

    test('unrestricted mode has all 10 editable operations', () {
      expect(ModeTemplates.unrestricted.length, 10);
      expect(
          ModeTemplates.unrestricted, contains(AutonomyOperation.prCreation));
    });

    test('forMode returns correct template', () {
      expect(ModeTemplates.forMode(AutonomyMode.manual), ModeTemplates.manual);
      expect(ModeTemplates.forMode(AutonomyMode.assist), ModeTemplates.assist);
      expect(ModeTemplates.forMode(AutonomyMode.semiAutonomous),
          ModeTemplates.semiAutonomous);
      expect(ModeTemplates.forMode(AutonomyMode.fullyAutonomous),
          ModeTemplates.fullyAutonomous);
      expect(ModeTemplates.forMode(AutonomyMode.unrestricted),
          ModeTemplates.unrestricted);
    });

    test('createSettingsForMode creates valid settings', () {
      for (final mode in AutonomyMode.values) {
        final settings = ModeTemplates.createSettingsForMode(mode);
        expect(settings.mode, mode);
        expect(settings.editableOperations, ModeTemplates.forMode(mode));
        expect(settings.budget, const AutonomyBudget());
      }
    });
  });
}
