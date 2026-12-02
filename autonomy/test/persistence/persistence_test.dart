import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('InMemoryPersistence', () {
    test('read returns null when no data written', () async {
      final persistence = InMemoryPersistence();
      await persistence.initialize();
      final result = await persistence.read();
      expect(result, isNull);
      await persistence.close();
    });

    test('write and read roundtrip', () async {
      final persistence = InMemoryPersistence();
      await persistence.initialize();
      await persistence.write('{"test": "data"}');
      final result = await persistence.read();
      expect(result, '{"test": "data"}');
      await persistence.close();
    });

    test('write replaces previous data', () async {
      final persistence = InMemoryPersistence();
      await persistence.initialize();
      await persistence.write('first');
      await persistence.write('second');
      final result = await persistence.read();
      expect(result, 'second');
      await persistence.close();
    });

    test('close clears data', () async {
      final persistence = InMemoryPersistence();
      await persistence.initialize();
      await persistence.write('data');
      await persistence.close();
      final result = await persistence.read();
      expect(result, isNull);
    });
  });

  group('SettingsCodec', () {
    const codec = SettingsCodec();

    test('encode produces approved flat schema', () {
      final settings = AutonomySettings.defaults();
      final encoded = codec.encode(settings);
      expect(
        encoded.keys.toSet(),
        {'schemaVersion', 'mode', 'permissions', 'approvals', 'budget'},
      );
      expect(encoded.containsKey('settings'), isFalse);
      expect(encoded['schemaVersion'], SettingsCodec.currentSchemaVersion);
      expect(encoded['mode'], 'manual');
      expect(encoded['permissions'], ['taskExecution']);
      expect(encoded['approvals'], {'taskExecution': 'notRequired'});
      expect(encoded['budget'], const AutonomyBudget().toJson());
    });

    test('decode rejects unknown mode', () {
      final data = {
        'schemaVersion': 1,
        'mode': 'unknown_mode',
        'permissions': ['taskExecution'],
        'approvals': {'taskExecution': 'notRequired'},
        'budget': {
          'maxTasksPerRun': 10,
          'maxStepsPerTask': 12,
          'maxFixAttempts': 2,
          'maxRunMinutes': 60,
        },
      };
      expect(() => codec.decode(data), throwsFormatException);
    });

    test('decode rejects unsupported schema version', () {
      expect(
        () => codec.decode({'schemaVersion': 2, 'mode': 'manual'}),
        throwsFormatException,
      );
    });

    test('decode rejects non-numeric budget values', () {
      final data = {
        'schemaVersion': 1,
        'mode': 'manual',
        'permissions': ['taskExecution'],
        'approvals': <String, String>{},
        'budget': {
          'maxTasksPerRun': 'lots',
        },
      };
      expect(() => codec.decode(data), throwsFormatException);
    });

    test('v0 to v1 migration fills missing fields from mode template', () {
      final v0Data = {
        'schemaVersion': 0,
        'mode': 'assist',
      };
      final settings = codec.decode(v0Data);
      expect(settings.mode, AutonomyMode.assist);
      expect(settings.editableOperations, ModeTemplates.assist);
      expect(
        settings.operationPolicies,
        ModeTemplates.defaultPoliciesForMode(AutonomyMode.assist),
      );
      expect(settings.budget, const AutonomyBudget());
    });

    test('budget clamping enforces limits', () {
      final data = {
        'schemaVersion': 1,
        'mode': 'manual',
        'permissions': ['taskExecution'],
        'approvals': <String, String>{},
        'budget': {
          'maxTasksPerRun': 5000,
          'maxStepsPerTask': 5000,
          'maxFixAttempts': 100,
          'maxRunMinutes': 10000,
        },
      };
      final settings = codec.decode(data);
      expect(settings.budget.maxTasksPerRun, 1000);
      expect(settings.budget.maxStepsPerTask, 1000);
      expect(settings.budget.maxFixAttempts, 10);
      expect(settings.budget.maxRunMinutes, 1440);
    });

    test('budget clamping handles negative values', () {
      final data = {
        'schemaVersion': 1,
        'mode': 'manual',
        'permissions': ['taskExecution'],
        'approvals': <String, String>{},
        'budget': {
          'maxTasksPerRun': -5,
          'maxStepsPerTask': -5,
          'maxFixAttempts': -1,
          'maxRunMinutes': -1,
        },
      };
      final settings = codec.decode(data);
      expect(settings.budget.maxTasksPerRun, greaterThanOrEqualTo(1));
      expect(settings.budget.maxStepsPerTask, greaterThanOrEqualTo(1));
      expect(settings.budget.maxFixAttempts, greaterThanOrEqualTo(0));
      expect(settings.budget.maxRunMinutes, greaterThanOrEqualTo(1));
    });

    test('validateEnum works for all enum types', () {
      expect(codec.validateEnum('AutonomyMode', 'manual'), true);
      expect(codec.validateEnum('AutonomyMode', 'invalid'), false);
      expect(codec.validateEnum('ApprovalPolicy', 'notRequired'), true);
      expect(codec.validateEnum('ApprovalPolicy', 'invalid'), false);
      expect(codec.validateEnum('AutonomyOperation', 'taskExecution'), true);
      expect(codec.validateEnum('AutonomyOperation', 'invalid'), false);
    });

    test('encodeToJsonString produces valid string', () {
      final settings = AutonomySettings.defaults();
      final jsonString = codec.encodeToJsonString(settings);
      expect(jsonString, contains('schemaVersion'));
      expect(jsonString, contains('"permissions"'));
      expect(jsonString, contains('"approvals"'));
      expect(jsonString, contains('"budget"'));
      expect(jsonString, isNot(contains('"settings"')));
    });

    test('sanitization removes control characters', () {
      final data = {
        'schemaVersion': 0,
        'mode': 'as\x00sist',
        'permissions': ['task\x01Execution'],
      };
      final settings = codec.decode(data);
      expect(settings.mode, AutonomyMode.assist);
      expect(
        settings.editableOperations,
        {AutonomyOperation.taskExecution},
      );
    });
  });

  group('AutonomyStore', () {
    test('initialize sets isInitialized flag', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      expect(store.isInitialized, false);
      await store.initialize();
      expect(store.isInitialized, true);
      await store.close();
    });

    test('appendRunRecord stores raw strings', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      store.appendRunRecord('run:1:started');
      store.appendRunRecord('run:2:completed');
      expect(store.runRecords.length, 2);
      expect(store.runRecords[0], 'run:1:started');
      expect(store.runRecords[1], 'run:2:completed');
      await store.close();
    });

    test('auditLog records operations', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      store.auditLog.recordOperationApproved('taskExecution', 'test');
      expect(store.auditLog.count, 1);
      await store.close();
    });

    test('runRecords are passed through as raw strings', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      const rawRecord = '2024-01-01T00:00:00Z | taskPlanning | allowed';
      store.appendRunRecord(rawRecord);
      expect(store.runRecords.first, rawRecord);
      await store.close();
    });
  });

  group('AuditLog', () {
    test('maxEntries enforces 500 cap', () {
      final auditLog = AuditLog();
      for (var i = 0; i < 600; i++) {
        auditLog.add(AuditEntry(
          timestamp: DateTime.now(),
          type: AuditEntryType.storageAnomaly,
          message: 'Test $i',
        ));
      }
      expect(auditLog.count, 500);
    });

    test('recordStorageAnomaly creates correct entry', () {
      final auditLog = AuditLog();
      auditLog.recordStorageAnomaly('Test anomaly', metadata: {'key': 'value'});
      expect(auditLog.count, 1);
      expect(auditLog.entries.first.type, AuditEntryType.storageAnomaly);
      expect(auditLog.entries.first.message, 'Test anomaly');
      expect(auditLog.entries.first.metadata?['key'], 'value');
    });

    test('recordCorruptionQuarantine stores raw payload', () {
      final auditLog = AuditLog();
      auditLog.recordCorruptionQuarantine('corrupted_raw_data', 'Invalid JSON');
      expect(auditLog.count, 1);
      expect(auditLog.entries.first.type, AuditEntryType.corruptionQuarantine);
      expect(
          auditLog.entries.first.metadata?['rawPayload'], 'corrupted_raw_data');
    });

    test('recordBudgetExceeded stores current and max', () {
      final auditLog = AuditLog();
      auditLog.recordBudgetExceeded('tasks', 15, 10);
      expect(auditLog.count, 1);
      expect(auditLog.entries.first.metadata?['current'], 15);
      expect(auditLog.entries.first.metadata?['max'], 10);
    });

    test('toJsonList serializes correctly', () {
      final auditLog = AuditLog();
      auditLog.recordOperationApproved('test', 'details');
      final json = auditLog.toJsonList();
      expect(json, isA<List>());
      expect(json.length, 1);
      expect(json.first['type'], 'operationApproved');
    });

    test('onEntry callback fires for every recorded entry (Phase 8)', () {
      final seen = <AuditEntry>[];
      final auditLog = AuditLog(onEntry: seen.add);
      auditLog.recordOperationApproved('taskExecution', 'details');
      auditLog.recordOperationBlocked('gitPush', 'hard approval');
      expect(seen, hasLength(2));
      expect(seen[0].type, AuditEntryType.operationApproved);
      expect(seen[1].type, AuditEntryType.operationBlocked);
    });

    test('AuditEntry JSON roundtrip preserves type and metadata (Phase 8)', () {
      final auditLog = AuditLog();
      auditLog.recordBudgetExceeded('tasks', 15, 10);
      final json = auditLog.toJsonList().single;
      final jsonString = jsonEncode(json);
      final restored = AuditEntry.fromJson(
        jsonDecode(jsonString) as Map<String, dynamic>,
      );
      expect(restored.type, AuditEntryType.budgetExceeded);
      expect(restored.message, contains('tasks'));
      expect(restored.metadata?['current'], 15);
      expect(restored.metadata?['max'], 10);
    });

    test('AuditEntry.fromJson falls back for unknown type (Phase 8)', () {
      final restored = AuditEntry.fromJson(const {
        'type': 'notAType',
        'message': 'legacy',
      });
      expect(restored.type, AuditEntryType.storageAnomaly);
      expect(restored.message, 'legacy');
    });
  });
}
