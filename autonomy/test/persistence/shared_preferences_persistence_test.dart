import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:autonomy/autonomy.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SharedPreferencesPersistence', () {
    test('read returns null when nothing written', () async {
      final persistence = SharedPreferencesPersistence();
      await persistence.initialize();
      expect(await persistence.read(), isNull);
      await persistence.close();
    });

    test('write and read roundtrip', () async {
      final persistence = SharedPreferencesPersistence();
      await persistence.initialize();
      await persistence.write('{"schemaVersion":1,"mode":"assist"}');
      expect(await persistence.read(), '{"schemaVersion":1,"mode":"assist"}');
      await persistence.close();
    });

    test('write replaces previous data', () async {
      final persistence = SharedPreferencesPersistence();
      await persistence.initialize();
      await persistence.write('first');
      await persistence.write('second');
      expect(await persistence.read(), 'second');
      await persistence.close();
    });

    test('read after close returns null', () async {
      final persistence = SharedPreferencesPersistence();
      await persistence.initialize();
      await persistence.write('data');
      await persistence.close();
      expect(await persistence.read(), isNull);
    });

    test('store persists settings through SharedPreferencesPersistence',
        () async {
      final store = AutonomyStore(persistence: SharedPreferencesPersistence());
      await store.initialize();
      await store.updateSettings(
        ModeTemplates.createSettingsForMode(AutonomyMode.fullyAutonomous),
      );
      await store.close();

      final reopened =
          AutonomyStore(persistence: SharedPreferencesPersistence());
      await reopened.initialize();
      expect(reopened.settings.mode, AutonomyMode.fullyAutonomous);
      expect(
          reopened.settings.editableOperations, ModeTemplates.fullyAutonomous);
      await reopened.close();
    });
  });
}
