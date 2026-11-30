import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('DIAGNOSTIC decode path tracing', () {
    test('trace _decodeBudget directly with same data', () {
      const codec = SettingsCodec();
      
      // Test data matching what _decodeSettings would receive
      final settingsData = {
        'mode': 'manual',
        'editableOperations': ['taskExecution'],
        'operationPolicies': <String, dynamic>{},
        'budget': {
          'maxTasksPerRun': 5000,
          'maxStepsPerTask': 5000,
          'maxFixAttempts': 100,
          'maxRunMinutes': 10000,
        },
      };
      
      // Extract budget like _decodeSettings does
      final budgetJson = settingsData['budget'] as Map<String, dynamic>?;
      print('DEBUG budgetJson: $budgetJson');
      print('DEBUG budgetJson type: ${budgetJson.runtimeType}');
      print('DEBUG maxTasksPerRun value: ${budgetJson?['maxTasksPerRun']}');
      print('DEBUG maxTasksPerRun runtimeType: ${budgetJson?['maxTasksPerRun'].runtimeType}');
      
      // Test _toInt with this value
      final maxTasks = budgetJson?['maxTasksPerRun'];
      print('DEBUG maxTasks is int: ${maxTasks is int}');
      print('DEBUG maxTasks is num: ${maxTasks is num}');
      
      // Now call decode through the full path
      final data = {
        'schemaVersion': 1,
        'settings': settingsData,
      };
      final settings = codec.decode(data);
      print('DEBUG decoded budget.maxTasksPerRun: ${settings.budget.maxTasksPerRun}');
      print('DEBUG decoded budget object: ${settings.budget}');
      
      // Direct budget decode - can't call private method, just verify through decode result
      expect(settings.budget.maxTasksPerRun, 1000, reason: 'Should clamp 5000 to 1000');
    });

    test('trace v0 migration editableOperations', () {
      const codec = SettingsCodec();
      
      final v0Data = {
        'schemaVersion': 0,
        'mode': 'assist',
      };
      
      // The v0 spec has NO permissions/editableOperations field
      // So migration should derive default editable operations from mode
      final settings = codec.decode(v0Data);
      
      print('DEBUG v0 settings.mode: ${settings.mode}');
      print('DEBUG v0 settings.editableOperations: ${settings.editableOperations}');
      print('DEBUG v0 settings.operationPolicies: ${settings.operationPolicies}');
      
      // According to spec, v0 without explicit permissions should use mode-based defaults
      // Manual = only taskExecution
      // Assist = taskExecution + taskPlanning, codeModification, bugFixing, testExecution, documentationUpdates
      expect(settings.mode, AutonomyMode.assist);
      expect(settings.editableOperations.isNotEmpty, true, 
          reason: 'Assist mode should have default editable operations');
    });
  });
}
