import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('DIAGNOSTIC codec tests', () {
    test('DEBUG: budget clamping direct test', () {
      const codec = SettingsCodec();
      final data = {
        'schemaVersion': 1,
        'settings': {
          'mode': 'manual',
          'editableOperations': ['taskExecution'],
          'operationPolicies': {},
          'budget': {
            'maxTasksPerRun': 5000,
            'maxStepsPerTask': 5000,
            'maxFixAttempts': 100,
            'maxRunMinutes': 10000,
          },
        },
      };
      print('INPUT DATA: $data');
      final settings = codec.decode(data);
      print('DECODED budget.maxTasksPerRun: ${settings.budget.maxTasksPerRun}');
      print('DECODED settings.mode: ${settings.mode}');
      expect(settings.budget.maxTasksPerRun, 1000);
    });

    test('DEBUG: v0 migration direct test', () {
      const codec = SettingsCodec();
      final v0Data = {
        'schemaVersion': 0,
        'mode': 'assist',
      };
      print('V0 INPUT DATA: $v0Data');
      final settings = codec.decode(v0Data);
      print('V0 DECODED mode: ${settings.mode}');
      print('V0 DECODED editableOps: ${settings.editableOperations}');
      expect(settings.mode, AutonomyMode.assist);
      expect(settings.editableOperations.isNotEmpty, true);
    });
  });
}
