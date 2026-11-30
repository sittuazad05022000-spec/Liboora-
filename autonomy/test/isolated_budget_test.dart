import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('ISOLATED budget decoding', () {
    test('direct AutonomyBudget creation with 5000', () {
      // Create budget directly with value 5000
      final budget = AutonomyBudget(
        maxTasksPerRun: 5000,
        maxStepsPerTask: 5000,
        maxFixAttempts: 100,
        maxRunMinutes: 10000,
      );
      print('DIRECT budget.maxTasksPerRun: ${budget.maxTasksPerRun}');
      expect(budget.maxTasksPerRun, 5000); // Should be 5000, no clamping at construction
    });

    test('AutonomyBudget.fromJson with 5000', () {
      // Test fromJson which does NO clamping
      final budget = AutonomyBudget.fromJson({
        'maxTasksPerRun': 5000,
        'maxStepsPerTask': 5000,
        'maxFixAttempts': 100,
        'maxRunMinutes': 10000,
      });
      print('fromJson budget.maxTasksPerRun: ${budget.maxTasksPerRun}');
      expect(budget.maxTasksPerRun, 5000); // fromJson does NOT clamp
    });

    test('decode full data through SettingsCodec - budget only', () {
      const codec = SettingsCodec();
      
      // Test data with ONLY budget at top level (flat schema)
      final flatData = {
        'schemaVersion': 1,
        'mode': 'manual',
        'budget': {
          'maxTasksPerRun': 5000,
          'maxStepsPerTask': 5000,
          'maxFixAttempts': 100,
          'maxRunMinutes': 10000,
        },
      };
      
      final settings = codec.decode(flatData);
      print('FLAT schema decode budget.maxTasksPerRun: ${settings.budget.maxTasksPerRun}');
      
      // This should clamp 5000 -> 1000
      expect(settings.budget.maxTasksPerRun, 1000);
    });

    test('decode data with nested settings - budget only', () {
      const codec = SettingsCodec();
      
      // Test data with nested settings (current implementation schema)
      final nestedData = {
        'schemaVersion': 1,
        'settings': {
          'mode': 'manual',
          'budget': {
            'maxTasksPerRun': 5000,
            'maxStepsPerTask': 5000,
            'maxFixAttempts': 100,
            'maxRunMinutes': 10000,
          },
        },
      };
      
      final settings = codec.decode(nestedData);
      print('NESTED schema decode budget.maxTasksPerRun: ${settings.budget.maxTasksPerRun}');
      
      // This should clamp 5000 -> 1000
      expect(settings.budget.maxTasksPerRun, 1000);
    });

    test('decode budget with JSON-parse numeric type', () {
      const codec = SettingsCodec();
      
      // Simulate JSON.parse result where numbers might be double
      final jsonString = '{"schemaVersion":1,"settings":{"mode":"manual","budget":{"maxTasksPerRun":5000}}}';
      final parsed = json.decode(jsonString);
      print('Parsed type of maxTasksPerRun: ${(parsed['settings']['budget']['maxTasksPerRun']).runtimeType}');
      
      final settings = codec.decode(parsed as Map<String, dynamic>);
      print('JSON-parse decode budget.maxTasksPerRun: ${settings.budget.maxTasksPerRun}');
      expect(settings.budget.maxTasksPerRun, 1000);
    });
  });

  group('ISOLATED v0 migration', () {
    test('v0 with mode assist, no permissions - mode should be assist', () {
      const codec = SettingsCodec();
      final v0Data = {'schemaVersion': 0, 'mode': 'assist'};
      final settings = codec.decode(v0Data);
      expect(settings.mode, AutonomyMode.assist);
    });

    test('v0 with mode assist, no permissions - editableOperations from mode', () {
      const codec = SettingsCodec();
      final v0Data = {'schemaVersion': 0, 'mode': 'assist'};
      final settings = codec.decode(v0Data);
      print('v0 decoded mode: ${settings.mode}');
      print('v0 decoded editableOperations: ${settings.editableOperations}');
      print('v0 decoded operationPolicies: ${settings.operationPolicies}');
      
      // For mode=assist, editableOperations should be the Assist template
      expect(settings.editableOperations.isNotEmpty, true,
          reason: 'Assist mode should derive default editable operations from mode template');
      expect(settings.editableOperations, ModeTemplates.assist);
    });

    test('ModeTemplates.createSettingsForMode(assist) sanity check', () {
      final settings = ModeTemplates.createSettingsForMode(AutonomyMode.assist);
      expect(settings.mode, AutonomyMode.assist);
      expect(settings.editableOperations, ModeTemplates.assist);
      expect(settings.editableOperations.length, 6);
    });
  });
}
