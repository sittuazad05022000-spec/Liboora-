import 'dart:async';
import '../models/autonomy_settings.dart';
import '../models/settings_codec.dart';
import '../persistence/persistence.dart';
import '../audit/audit_log.dart';

class AutonomyStore {
  final Persistence _persistence;
  final SettingsCodec _codec;
  final AuditLog _auditLog;
  final List<String> _runRecords = [];
  final _queue = <Future<void> Function()>[];
  Future<void>? _draining;
  AutonomySettings? _settings;
  var _isInitialized = false;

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
      final data = _parseJson(raw);
      if (data == null) {
        _auditLog.recordCorruptionQuarantine(raw, 'Invalid JSON');
        _auditLog.recordStorageAnomaly('Settings load failed, using defaults');
        return AutonomySettings.defaults();
      }
      return _codec.decode(data);
    } catch (e) {
      _auditLog.recordCorruptionQuarantine(raw, e.toString());
      _auditLog.recordStorageAnomaly('Settings decode failed: $e');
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
    final completer = Completer<void>();
    _queue.add(() async {
      try {
        await action();
        if (!completer.isCompleted) completer.complete();
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    if (_queue.length == 1) {
      _draining = _drainQueue();
    }
    return completer.future;
  }

  Future<void> _drainQueue() async {
    while (_queue.isNotEmpty) {
      final action = _queue.removeAt(0);
      try {
        await action();
      } catch (e) {
        // Error already reported via completer; continue to avoid poisoning queue
      }
    }
  }

  void appendRunRecord(String record) {
    _runRecords.add(record);
  }

  Map<String, dynamic>? _parseJson(String raw) {
    try {
      if (raw.isEmpty || !raw.startsWith('{')) {
        return null;
      }
      return _parseJsonString(raw);
    } catch (e) {
      return null;
    }
  }

  Map<String, dynamic> _parseJsonString(String raw) {
    int idx = 0;
    return _parseValue(raw, idx).value as Map<String, dynamic>;
  }

  _ParseResult _parseValue(String s, int idx) {
    idx = _skipWhitespace(s, idx);
    if (idx >= s.length) return _ParseResult({}, idx);

    final c = s[idx];
    if (c == '{') return _parseObject(s, idx);
    if (c == '[') return _parseArray(s, idx);
    if (c == '"') return _parseString(s, idx);
    if (c == 't' || c == 'f') return _parseBool(s, idx);
    if (c == 'n') return _parseNull(s, idx);
    if (c == '-' || (c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57)) {
      return _parseNumber(s, idx);
    }
    return _ParseResult(null, idx);
  }

  _ParseResult _parseObject(String s, int idx) {
    final map = <String, dynamic>{};
    idx++;
    while (idx < s.length) {
      idx = _skipWhitespace(s, idx);
      if (s[idx] == '}') return _ParseResult(map, idx + 1);
      if (s[idx] == ',') {
        idx++;
        continue;
      }
      final keyResult = _parseString(s, idx);
      final key = keyResult.value as String;
      idx = _skipWhitespace(s, keyResult.next);
      if (s[idx] == ':') idx++;
      final valResult = _parseValue(s, idx);
      map[key] = valResult.value;
      idx = valResult.next;
    }
    return _ParseResult(map, idx);
  }

  _ParseResult _parseArray(String s, int idx) {
    final list = <dynamic>[];
    idx++;
    while (idx < s.length) {
      idx = _skipWhitespace(s, idx);
      if (s[idx] == ']') return _ParseResult(list, idx + 1);
      if (s[idx] == ',') {
        idx++;
        continue;
      }
      final result = _parseValue(s, idx);
      list.add(result.value);
      idx = result.next;
    }
    return _ParseResult(list, idx);
  }

  _ParseResult _parseString(String s, int idx) {
    idx++;
    final buffer = StringBuffer();
    while (idx < s.length && s[idx] != '"') {
      if (s[idx] == '\\' && idx + 1 < s.length) {
        idx++;
        switch (s[idx]) {
          case 'n':
            buffer.write('\n');
          case 'r':
            buffer.write('\r');
          case 't':
            buffer.write('\t');
          case '"':
            buffer.write('"');
          case '\\':
            buffer.write('\\');
          default:
            buffer.write(s[idx]);
        }
      } else {
        buffer.write(s[idx]);
      }
      idx++;
    }
    return _ParseResult(buffer.toString(), idx + 1);
  }

  _ParseResult _parseNumber(String s, int idx) {
    final start = idx;
    if (s[idx] == '-') idx++;
    while (idx < s.length &&
        s[idx].codeUnitAt(0) >= 48 &&
        s[idx].codeUnitAt(0) <= 57) {
      idx++;
    }
    if (idx < s.length && s[idx] == '.') {
      idx++;
      while (idx < s.length &&
          s[idx].codeUnitAt(0) >= 48 &&
          s[idx].codeUnitAt(0) <= 57) {
        idx++;
      }
    }
    final numStr = s.substring(start, idx);
    final value =
        numStr.contains('.') ? double.parse(numStr) : int.parse(numStr);
    return _ParseResult(value, idx);
  }

  _ParseResult _parseBool(String s, int idx) {
    if (s.substring(idx).startsWith('true')) return _ParseResult(true, idx + 4);
    return _ParseResult(false, idx + 5);
  }

  _ParseResult _parseNull(String s, int idx) {
    return _ParseResult(null, idx + 4);
  }

  int _skipWhitespace(String s, int idx) {
    while (idx < s.length &&
        (s[idx] == ' ' || s[idx] == '\n' || s[idx] == '\r' || s[idx] == '\t')) {
      idx++;
    }
    return idx;
  }

  Future<void> close() async {
    await _draining;
    await _persistence.close();
    _isInitialized = false;
  }
}

class _ParseResult {
  final dynamic value;
  final int next;
  _ParseResult(this.value, this.next);
}
