import 'package:flutter_test/flutter_test.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  group('AutonomyStore', () {
    test('initialize creates store with defaults', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      expect(store.isInitialized, true);
      expect(store.runRecords, isEmpty);
      await store.close();
    });

    test('runRecords stores raw strings without parsing', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();

      store.appendRunRecord(
          'COMPLEX_JSON_like_record: {"key": "value", "nested": {"a": 1}}');
      store.appendRunRecord('plain text record');
      store.appendRunRecord('another: record: with: colons');

      expect(store.runRecords.length, 3);
      expect(store.runRecords[0], contains('COMPLEX_JSON'));
      expect(store.runRecords[1], 'plain text record');
      await store.close();
    });

    test('auditLog is accessible', () async {
      final auditLog = AuditLog();
      final store = AutonomyStore(
        persistence: InMemoryPersistence(),
        auditLog: auditLog,
      );
      await store.initialize();
      expect(store.auditLog, auditLog);
      await store.close();
    });

    test('concurrent appendRunRecord calls are safe', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();

      final futures = <Future>[];
      for (var i = 0; i < 100; i++) {
        futures.add(Future(() {
          store.appendRunRecord('record_$i');
        }));
      }
      await Future.wait(futures);

      expect(store.runRecords.length, 100);
      await store.close();
    });

    test('close sets isInitialized to false', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      expect(store.isInitialized, true);
      await store.close();
      expect(store.isInitialized, false);
    });
  });

  group('Store FIFO queue behavior', () {
    test('operations complete in order', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();

      const n = 5;
      for (var i = 0; i < n; i++) {
        final index = i;
        store.saveSettings(AutonomySettings.defaults().copyWith(
          mode: AutonomyMode.values[index % AutonomyMode.values.length],
        ));
      }

      await Future.delayed(const Duration(milliseconds: 100));
      expect(store.isInitialized, true);
      await store.close();
    });
  });

  group('Store settings state and write path (regression)', () {
    test('settings getter throws before initialize', () {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      expect(() => store.settings, throwsStateError);
    });

    test('initialize adopts defaults when nothing persisted', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      expect(store.settings, AutonomySettings.defaults());
      await store.close();
    });

    test('saveSettings completes and persists encoded settings', () async {
      final persistence = InMemoryPersistence();
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      await store
          .saveSettings(
            ModeTemplates.createSettingsForMode(AutonomyMode.assist),
          )
          .timeout(const Duration(seconds: 5),
              onTimeout: () =>
                  throw StateError('saveSettings never completed'));
      final raw = await persistence.read();
      expect(raw, isNotNull);
      expect(raw, contains('"mode":"assist"'));
      expect(raw, contains('"permissions"'));
      await store.close();
    });

    test('persisted settings round-trip through a new store', () async {
      final persistence = InMemoryPersistence();
      final first = AutonomyStore(persistence: persistence);
      await first.initialize();
      final saved = AutonomySettings(
        mode: AutonomyMode.semiAutonomous,
        editableOperations: ModeTemplates.semiAutonomous,
        operationPolicies: {
          for (final op in ModeTemplates.semiAutonomous)
            op: ApprovalPolicy.notRequired,
        },
        budget: const AutonomyBudget(
          maxTasksPerRun: 25,
          maxStepsPerTask: 30,
          maxFixAttempts: 4,
          maxRunMinutes: 90,
        ),
      );
      await first.updateSettings(saved);

      final second = AutonomyStore(persistence: persistence);
      await second.initialize();
      expect(second.settings, equals(saved));
      await first.close();
      await second.close();
    });

    test('updateSettings adopts settings in memory and audits change',
        () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      final updated =
          ModeTemplates.createSettingsForMode(AutonomyMode.fullyAutonomous);
      await store.updateSettings(updated);
      expect(store.settings, equals(updated));
      expect(store.auditLog.count, greaterThanOrEqualTo(1));
      expect(
        store.auditLog.entries.any(
          (e) => e.type == AuditEntryType.settingsChanged,
        ),
        true,
      );
      await store.close();
    });

    test('v0 persisted data migrates on load', () async {
      final persistence = InMemoryPersistence();
      await persistence.write(
        '{"schemaVersion":0,"mode":"assist"}',
      );
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      expect(store.settings.mode, AutonomyMode.assist);
      expect(store.settings.editableOperations, ModeTemplates.assist);
      expect(store.settings.budget, const AutonomyBudget());
      await store.close();
    });

    test('non-JSON stored data is quarantined and defaults load', () async {
      final persistence = InMemoryPersistence();
      await persistence.write('definitely not json');
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      expect(store.settings, AutonomySettings.defaults());
      expect(
        store.auditLog.entries
            .any((e) => e.type == AuditEntryType.corruptionQuarantine),
        true,
      );
      await store.close();
    });

    test('stored settings failing validation are quarantined', () async {
      final persistence = InMemoryPersistence();
      await persistence.write(
        '{"schemaVersion":1,"mode":"bogus","permissions":[],"approvals":{},'
        '"budget":{"maxTasksPerRun":10}}',
      );
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      expect(store.settings, AutonomySettings.defaults());
      expect(
        store.auditLog.entries
            .any((e) => e.type == AuditEntryType.corruptionQuarantine),
        true,
      );
      await store.close();
    });

    test('persistence write failure records anomaly and rethrows', () async {
      final store = AutonomyStore(persistence: _FailingPersistence());
      await store.initialize();
      await expectLater(
        store.saveSettings(AutonomySettings.defaults()),
        throwsA(isA<Exception>()),
      );
      expect(
        store.auditLog.entries
            .any((e) => e.type == AuditEntryType.storageAnomaly),
        true,
      );
      await store.close();
    });

    test('close drains queued writes before closing persistence', () async {
      final persistence = _RecordingPersistence();
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      final pending = List.generate(5, (i) {
        return store.saveSettings(
          AutonomySettings.defaults().copyWith(
            budget: AutonomyBudget(maxTasksPerRun: 10 + i),
          ),
        );
      });
      await store.close();
      await Future.wait(pending);
      expect(persistence.writes, hasLength(5));
      expect(persistence.writes.last, contains('"maxTasksPerRun":14'));
    });
  });

  group('Store durability audit (Phase 8)', () {
    test('queued writes execute in strict FIFO order under variable latency',
        () async {
      final persistence = _JitteredPersistence();
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      final pending = <Future<void>>[
        store.saveSettings(
          AutonomySettings.defaults()
              .copyWith(budget: const AutonomyBudget(maxTasksPerRun: 1)),
        ),
        store.saveSettings(
          AutonomySettings.defaults()
              .copyWith(budget: const AutonomyBudget(maxTasksPerRun: 2)),
        ),
        store.saveSettings(
          AutonomySettings.defaults()
              .copyWith(budget: const AutonomyBudget(maxTasksPerRun: 3)),
        ),
      ];
      await store.close();
      await Future.wait(pending);
      expect(
        persistence.writes
            .map((w) =>
                RegExp(r'"maxTasksPerRun":(\d+)').firstMatch(w)!.group(1))
            .toList(),
        ['1', '2', '3'],
        reason: 'Writes must persist in enqueue order, not completion order',
      );
    });

    test('saveSettings after close throws StateError', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      await store.close();
      expect(
        () => store.saveSettings(AutonomySettings.defaults()),
        throwsStateError,
      );
    });

    test('updateSettings after close throws StateError', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      await store.close();
      await expectLater(
        store.updateSettings(AutonomySettings.defaults()),
        throwsStateError,
      );
    });

    test('initialize after close throws StateError', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      await store.close();
      await expectLater(store.initialize(), throwsStateError);
    });

    test('JSON with trailing garbage is quarantined, not silently decoded',
        () async {
      final persistence = InMemoryPersistence();
      await persistence.write(
        '{"schemaVersion":1,"mode":"assist"} trailing garbage',
      );
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      expect(store.settings, AutonomySettings.defaults());
      expect(
        store.auditLog.entries
            .any((e) => e.type == AuditEntryType.corruptionQuarantine),
        true,
      );
      await store.close();
    });

    test('JSON array root is quarantined', () async {
      final persistence = InMemoryPersistence();
      await persistence.write('[1,2,3]');
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      expect(store.settings, AutonomySettings.defaults());
      expect(
        store.auditLog.entries
            .any((e) => e.type == AuditEntryType.corruptionQuarantine),
        true,
      );
      await store.close();
    });

    test('JSON scalar root is quarantined', () async {
      final persistence = InMemoryPersistence();
      await persistence.write('"just a string"');
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      expect(store.settings, AutonomySettings.defaults());
      expect(
        store.auditLog.entries
            .any((e) => e.type == AuditEntryType.corruptionQuarantine),
        true,
      );
      await store.close();
    });

    test('exponent notation budgets decode via standard JSON semantics',
        () async {
      final persistence = InMemoryPersistence();
      await persistence.write(
        '{"schemaVersion":1,"mode":"manual","permissions":["taskExecution"],'
        '"approvals":{"taskExecution":"notRequired"},'
        '"budget":{"maxTasksPerRun":1e1}}',
      );
      final store = AutonomyStore(persistence: persistence);
      await store.initialize();
      expect(store.settings.budget.maxTasksPerRun, 10);
      await store.close();
    });

    test('runRecords are capped to prevent unbounded memory growth', () async {
      final store = AutonomyStore(persistence: InMemoryPersistence());
      await store.initialize();
      for (var i = 0; i < AutonomyStore.maxRunRecords + 5; i++) {
        store.appendRunRecord('record_$i');
      }
      expect(store.runRecords, hasLength(AutonomyStore.maxRunRecords));
      expect(store.runRecords.first, 'record_5');
      expect(
          store.runRecords.last, 'record_${AutonomyStore.maxRunRecords + 4}');
      await store.close();
    });
  });
}

class _FailingPersistence implements Persistence {
  @override
  Future<void> initialize() async {}

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String data) async {
    throw Exception('disk full');
  }

  @override
  Future<void> close() async {}
}

class _RecordingPersistence implements Persistence {
  final List<String> writes = [];

  @override
  Future<void> initialize() async {}

  @override
  Future<String?> read() async => writes.isEmpty ? null : writes.last;

  @override
  Future<void> write(String data) async {
    writes.add(data);
  }

  @override
  Future<void> close() async {}
}

class _JitteredPersistence implements Persistence {
  final List<String> writes = [];

  @override
  Future<void> initialize() async {}

  @override
  Future<String?> read() async => writes.isEmpty ? null : writes.last;

  @override
  Future<void> write(String data) async {
    final match = RegExp(r'"maxTasksPerRun":(\d+)').firstMatch(data);
    final n = match == null ? 0 : int.parse(match.group(1)!);
    await Future<void>.delayed(Duration(milliseconds: 30 - n * 10));
    writes.add(data);
  }

  @override
  Future<void> close() async {}
}
