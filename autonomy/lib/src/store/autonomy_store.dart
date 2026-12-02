import 'dart:async';
import 'dart:convert';
import '../models/autonomy_settings.dart';
import '../models/settings_codec.dart';
import '../persistence/persistence.dart';
import '../audit/audit_log.dart';

class AutonomyStore {
  static const int maxRunRecords = 500;

  final Persistence _persistence;
  final SettingsCodec _codec;
  final AuditLog _auditLog;
  final List<String> _runRecords = [];
  final _queue = <Future<void> Function()>[];
  Future<void>? _draining;
  AutonomySettings? _settings;
  var _isInitialized = false;
  var _isClosed = false;

  AutonomyStore({
    required Persistence persistence,
    SettingsCodec? codec,
    AuditLog? auditLog,
  })  : _persistence = persistence,
        _codec = codec ?? const SettingsCodec(),
        _auditLog = auditLog ?? AuditLog();

  AuditLog get auditLog => _auditLog;
  List<String> get runRecords => List.unmodifiable(_runRecords);
  bool get isInitialized => _isInitialized;

  AutonomySettings get settings {
    final current = _settings;
    if (!_isInitialized || current == null) {
      throw StateError('AutonomyStore is not initialized');
    }
    return current;
  }

  Future<void> initialize() async {
    if (_isClosed) {
      throw StateError('AutonomyStore is closed');
    }
    await _persistence.initialize();
    _settings = await _loadSettings();
    _isInitialized = true;
  }

  Future<AutonomySettings> _loadSettings() async {
    final raw = await _persistence.read();
    if (raw == null || raw.isEmpty) {
      return AutonomySettings.defaults();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Stored settings must be a JSON object');
      }
      return _codec.decode(decoded);
    } catch (e) {
      _auditLog.recordCorruptionQuarantine(raw, e.toString());
      _auditLog.recordStorageAnomaly('Settings load failed, using defaults');
      return AutonomySettings.defaults();
    }
  }

  Future<void> saveSettings(AutonomySettings settings) {
    return _appendQueue(() async {
      try {
        final jsonString = _codec.encodeToJsonString(settings);
        await _persistence.write(jsonString);
        _auditLog.recordSettingsChanged(settings.toJson());
      } catch (e) {
        _auditLog.recordStorageAnomaly('Settings save failed: $e');
        rethrow;
      }
    });
  }

  Future<void> updateSettings(AutonomySettings settings) async {
    await saveSettings(settings);
    _settings = settings;
  }

  Future<void> _appendQueue(Future<void> Function() action) {
    if (_isClosed) {
      throw StateError('AutonomyStore is closed');
    }
    final completer = Completer<void>();
    _queue.add(() async {
      try {
        await action();
        if (!completer.isCompleted) completer.complete();
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    _draining ??= _drainQueue();
    return completer.future;
  }

  Future<void> _drainQueue() async {
    try {
      while (_queue.isNotEmpty) {
        final action = _queue.removeAt(0);
        try {
          await action();
        } catch (e) {
          // Error already reported via completer; continue to avoid poisoning queue
        }
      }
    } finally {
      _draining = null;
    }
  }

  void appendRunRecord(String record) {
    _runRecords.add(record);
    if (_runRecords.length > maxRunRecords) {
      _runRecords.removeAt(0);
    }
  }

  Future<void> close() async {
    _isClosed = true;
    await _draining;
    await _persistence.close();
    _isInitialized = false;
  }
}
