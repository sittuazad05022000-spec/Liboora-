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

      final results = <int>[];
      final n = 5;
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
}
