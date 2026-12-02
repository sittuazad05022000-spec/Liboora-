import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('SettingsCodec flat v1 schema (regression)', () {
    const codec = SettingsCodec();

    test('flat v1 budget 5000 clamps to boundaries', () {
      final settings = codec.decode({
        'schemaVersion': 1,
        'mode': 'manual',
        'permissions': ['taskExecution'],
        'approvals': {'taskExecution': 'notRequired'},
        'budget': {
          'maxTasksPerRun': 5000,
          'maxStepsPerTask': 5000,
          'maxFixAttempts': 100,
          'maxRunMinutes': 10000,
        },
      });
      expect(settings.budget.maxTasksPerRun, 1000);
      expect(settings.budget.maxStepsPerTask, 1000);
      expect(settings.budget.maxFixAttempts, 10);
      expect(settings.budget.maxRunMinutes, 1440);
    });

    test('flat v1 negative budget clamps to boundaries', () {
      final settings = codec.decode({
        'schemaVersion': 1,
        'mode': 'manual',
        'permissions': ['taskExecution'],
        'approvals': {},
        'budget': {
          'maxTasksPerRun': -5,
          'maxStepsPerTask': -5,
          'maxFixAttempts': -1,
          'maxRunMinutes': -1,
        },
      });
      expect(settings.budget.maxTasksPerRun, 1);
      expect(settings.budget.maxStepsPerTask, 1);
      expect(settings.budget.maxFixAttempts, 0);
      expect(settings.budget.maxRunMinutes, 1);
    });

    test('flat v1 integral double budget converts then clamps', () {
      final settings = codec.decode({
        'schemaVersion': 1,
        'mode': 'manual',
        'permissions': ['taskExecution'],
        'approvals': {},
        'budget': {
          'maxTasksPerRun': 5000.0,
          'maxStepsPerTask': 50.0,
          'maxFixAttempts': 4.0,
          'maxRunMinutes': 120.0,
        },
      });
      expect(settings.budget.maxTasksPerRun, 1000);
      expect(settings.budget.maxStepsPerTask, 50);
      expect(settings.budget.maxFixAttempts, 4);
      expect(settings.budget.maxRunMinutes, 120);
    });

    test('flat v1 in-range budget decodes unchanged', () {
      const budget = {
        'maxTasksPerRun': 50,
        'maxStepsPerTask': 100,
        'maxFixAttempts': 5,
        'maxRunMinutes': 120,
      };
      final settings = codec.decode({
        'schemaVersion': 1,
        'mode': 'manual',
        'permissions': ['taskExecution'],
        'approvals': {},
        'budget': budget,
      });
      expect(
          settings.budget,
          const AutonomyBudget(
            maxTasksPerRun: 50,
            maxStepsPerTask: 100,
            maxFixAttempts: 5,
            maxRunMinutes: 120,
          ));
    });

    test('flat v1 rejects non-numeric budget value', () {
      expect(
        () => codec.decode({
          'schemaVersion': 1,
          'mode': 'manual',
          'budget': {'maxTasksPerRun': 'many'},
        }),
        throwsFormatException,
      );
    });

    test('flat v1 rejects bool budget value', () {
      expect(
        () => codec.decode({
          'schemaVersion': 1,
          'mode': 'manual',
          'budget': {'maxStepsPerTask': true},
        }),
        throwsFormatException,
      );
    });

    test('flat v1 budget missing fields receive defaults', () {
      final settings = codec.decode({
        'schemaVersion': 1,
        'mode': 'manual',
        'budget': {},
      });
      expect(settings.budget, const AutonomyBudget());
    });

    test('flat v1 missing budget receives default budget', () {
      final settings = codec.decode({'schemaVersion': 1, 'mode': 'manual'});
      expect(settings.budget, const AutonomyBudget());
      expect(settings.mode, AutonomyMode.manual);
      expect(settings.editableOperations, isEmpty);
      expect(settings.operationPolicies, isEmpty);
    });

    test('flat v1 rejects invalid mode', () {
      expect(
        () => codec.decode({'schemaVersion': 1, 'mode': 'unknown_mode'}),
        throwsFormatException,
      );
    });

    test('flat v1 rejects unsupported schema version', () {
      expect(
        () => codec.decode({'schemaVersion': 2, 'mode': 'manual'}),
        throwsFormatException,
      );
    });

    test('encode produces exactly the approved flat schema', () {
      final encoded = codec
          .encode(ModeTemplates.createSettingsForMode(AutonomyMode.assist));
      expect(
        encoded.keys.toSet(),
        {'schemaVersion', 'mode', 'permissions', 'approvals', 'budget'},
      );
      expect(encoded.containsKey('settings'), isFalse);
      expect(encoded['schemaVersion'], SettingsCodec.currentSchemaVersion);
      expect(encoded['mode'], 'assist');
      expect(
        encoded['permissions'],
        ModeTemplates.assist.map((op) => op.name).toList(),
      );
      expect(
        encoded['approvals'],
        {
          for (final op in AutonomyOperation.values)
            if (op.isEditable)
              op.name: ModeTemplates.assist.contains(op)
                  ? 'notRequired'
                  : 'requireApproval',
        },
      );
      expect(
        encoded['budget'],
        const AutonomyBudget().toJson(),
      );
    });

    test('encode strips hard-approval and security-floor approval keys', () {
      const settings = AutonomySettings(
        mode: AutonomyMode.manual,
        editableOperations: {AutonomyOperation.taskExecution},
        operationPolicies: {
          AutonomyOperation.taskExecution: ApprovalPolicy.notRequired,
          AutonomyOperation.gitPush: ApprovalPolicy.requireApproval,
          AutonomyOperation.approvalBypass: ApprovalPolicy.requireApproval,
        },
      );
      final encoded = codec.encode(settings);
      expect(
        (encoded['approvals'] as Map).keys.toSet(),
        {'taskExecution'},
      );
    });

    test('decode strips unknown and hard/security-floor keys', () {
      final settings = codec.decode({
        'schemaVersion': 1,
        'mode': 'assist',
        'permissions': [
          'taskExecution',
          'forcePush',
          'secretAccess',
          'notAnOperation',
        ],
        'approvals': {
          'taskExecution': 'notRequired',
          'gitPush': 'notRequired',
          'auditDisabling': 'notRequired',
          'bogus': 'notRequired',
        },
      });
      expect(
        settings.editableOperations,
        {AutonomyOperation.taskExecution},
      );
      expect(
        settings.operationPolicies.keys.toSet(),
        {AutonomyOperation.taskExecution},
      );
    });

    test('flat v1 round-trip preserves settings', () {
      final original = AutonomySettings(
        mode: AutonomyMode.fullyAutonomous,
        editableOperations: ModeTemplates.fullyAutonomous,
        operationPolicies: {
          for (final op in ModeTemplates.fullyAutonomous)
            op: ApprovalPolicy.notRequired,
        },
        budget: const AutonomyBudget(
          maxTasksPerRun: 50,
          maxStepsPerTask: 100,
          maxFixAttempts: 5,
          maxRunMinutes: 120,
        ),
      );
      final decoded = codec.decode(codec.encode(original));
      expect(decoded, equals(original));
    });

    test('flat v1 round-trip through JSON string', () {
      final original =
          ModeTemplates.createSettingsForMode(AutonomyMode.semiAutonomous);
      final jsonString = codec.encodeToJsonString(original);
      final decoded =
          codec.decode(json.decode(jsonString) as Map<String, dynamic>);
      expect(decoded.mode, AutonomyMode.semiAutonomous);
      expect(decoded.editableOperations, ModeTemplates.semiAutonomous);
      expect(
        decoded.operationPolicies,
        {
          for (final op in AutonomyOperation.values)
            if (op.isEditable)
              op: ModeTemplates.semiAutonomous.contains(op)
                  ? ApprovalPolicy.notRequired
                  : ApprovalPolicy.requireApproval,
        },
      );
      expect(decoded.budget, const AutonomyBudget());
      expect(jsonString, isNot(contains('"settings"')));
    });
  });

  group('v0 migration (regression)', () {
    const codec = SettingsCodec();

    test('v0 assist without permissions populates full assist template', () {
      final settings = codec.decode({'schemaVersion': 0, 'mode': 'assist'});
      expect(settings.mode, AutonomyMode.assist);
      expect(settings.editableOperations, ModeTemplates.assist);
      expect(settings.editableOperations.length, 6);
      expect(
        settings.editableOperations,
        containsAll(<AutonomyOperation>[
          AutonomyOperation.taskExecution,
          AutonomyOperation.taskPlanning,
          AutonomyOperation.codeModification,
          AutonomyOperation.bugFixing,
          AutonomyOperation.testExecution,
          AutonomyOperation.documentationUpdates,
        ]),
      );
    });

    test('v0 assist without approvals receives template approvals', () {
      final settings = codec.decode({'schemaVersion': 0, 'mode': 'assist'});
      expect(
        settings.operationPolicies,
        ModeTemplates.defaultPoliciesForMode(AutonomyMode.assist),
      );
    });

    test('v0 missing fields receive approved defaults', () {
      final settings = codec.decode({'schemaVersion': 0});
      expect(settings.mode, AutonomyMode.manual);
      expect(settings.editableOperations, ModeTemplates.manual);
      expect(
        settings.operationPolicies,
        ModeTemplates.defaultPoliciesForMode(AutonomyMode.manual),
      );
      expect(settings.budget, const AutonomyBudget());
    });

    test('v0 each mode receives its exact approved template', () {
      for (final mode in AutonomyMode.values) {
        final settings = codec.decode({'schemaVersion': 0, 'mode': mode.name});
        expect(settings.mode, mode);
        expect(settings.editableOperations, ModeTemplates.forMode(mode));
        expect(
          settings.operationPolicies,
          ModeTemplates.defaultPoliciesForMode(mode),
        );
        expect(settings.budget, const AutonomyBudget());
      }
    });

    test('v0 explicit valid permissions are preserved', () {
      final settings = codec.decode({
        'schemaVersion': 0,
        'mode': 'assist',
        'permissions': ['taskExecution', 'bugFixing'],
        'approvals': {'taskExecution': 'notRequired'},
      });
      expect(settings.mode, AutonomyMode.assist);
      expect(
        settings.editableOperations,
        {AutonomyOperation.taskExecution, AutonomyOperation.bugFixing},
      );
      expect(
        settings.operationPolicies,
        {AutonomyOperation.taskExecution: ApprovalPolicy.notRequired},
      );
    });

    test('v0 explicit empty permissions are preserved', () {
      final settings = codec.decode({
        'schemaVersion': 0,
        'mode': 'assist',
        'permissions': <String>[],
      });
      expect(settings.editableOperations, isEmpty);
    });

    test('v0 explicit budget is clamped, not defaulted', () {
      final settings = codec.decode({
        'schemaVersion': 0,
        'mode': 'manual',
        'budget': {'maxTasksPerRun': 5000, 'maxRunMinutes': 10000},
      });
      expect(settings.budget.maxTasksPerRun, 1000);
      expect(settings.budget.maxRunMinutes, 1440);
      expect(settings.budget.maxStepsPerTask, 12);
      expect(settings.budget.maxFixAttempts, 2);
    });

    test('v0 invalid mode is rejected', () {
      expect(
        () => codec.decode({'schemaVersion': 0, 'mode': 'bogus'}),
        throwsFormatException,
      );
    });

    test('v0 non-numeric budget value is rejected', () {
      expect(
        () => codec.decode({
          'schemaVersion': 0,
          'mode': 'assist',
          'budget': {'maxTasksPerRun': 'many'},
        }),
        throwsFormatException,
      );
    });

    test('v0 control characters are sanitized before decoding', () {
      final settings = codec.decode({
        'schemaVersion': 0,
        'mode': 'as\x00sist',
        'permissions': ['task\x01Execution'],
      });
      expect(settings.mode, AutonomyMode.assist);
      expect(
        settings.editableOperations,
        {AutonomyOperation.taskExecution},
      );
    });

    test('v0 migration result re-encodes to flat v1 schema', () {
      final settings = codec.decode({'schemaVersion': 0, 'mode': 'assist'});
      final encoded = codec.encode(settings);
      expect(encoded['schemaVersion'], SettingsCodec.currentSchemaVersion);
      expect(
        encoded.keys.toSet(),
        {'schemaVersion', 'mode', 'permissions', 'approvals', 'budget'},
      );
      final decoded = codec.decode(encoded);
      expect(decoded.mode, AutonomyMode.assist);
      expect(decoded.editableOperations, ModeTemplates.assist);
    });

    test('decoded settings collections are unmodifiable (Phase 8)', () {
      final settings = codec.decode({
        'schemaVersion': 1,
        'mode': 'assist',
        'permissions': ['taskExecution'],
        'approvals': {'taskExecution': 'requireApproval'},
      });
      expect(
        () => settings.editableOperations.add(AutonomyOperation.gitCommit),
        throwsUnsupportedError,
      );
      expect(
        () => settings.operationPolicies[AutonomyOperation.taskExecution] =
            ApprovalPolicy.notRequired,
        throwsUnsupportedError,
      );
      expect(settings.editableOperations, {AutonomyOperation.taskExecution});
      expect(
        settings.operationPolicies[AutonomyOperation.taskExecution],
        ApprovalPolicy.requireApproval,
      );
    });

    test('non-numeric schemaVersion is rejected (Phase 8)', () {
      expect(
        () => codec.decode({'schemaVersion': true, 'mode': 'manual'}),
        throwsFormatException,
      );
      expect(
        () => codec.decode({'schemaVersion': '1', 'mode': 'manual'}),
        throwsFormatException,
      );
    });

    test('integral-double schemaVersion is accepted (Phase 8)', () {
      final settings = codec.decode({'schemaVersion': 1.0, 'mode': 'manual'});
      expect(settings.mode, AutonomyMode.manual);
    });
  });
}
