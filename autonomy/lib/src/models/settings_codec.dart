import '../models/autonomy_budget.dart';
import '../models/autonomy_enums.dart';
import '../models/autonomy_operation.dart';
import '../models/autonomy_settings.dart';

class SettingsCodec {
  const SettingsCodec();

  static const int currentSchemaVersion = 1;
  static const int legacySchemaVersion = 0;

  Map<String, dynamic> encode(AutonomySettings settings) {
    return {
      'schemaVersion': currentSchemaVersion,
      'settings': settings.toJson(),
    };
  }

  AutonomySettings decode(Map<String, dynamic> data) {
    final version = data['schemaVersion'] as int? ?? legacySchemaVersion;
    if (version < currentSchemaVersion) {
      return _migrate(version, data);
    }
    final settingsData = data['settings'] as Map<String, dynamic>?;
    if (settingsData != null) {
      return _decodeSettings(settingsData);
    }
    return AutonomySettings.defaults();
  }

  AutonomySettings _migrate(int fromVersion, Map<String, dynamic> data) {
    if (fromVersion == 0) {
      return _migrateV0toV1(data);
    }
    return AutonomySettings.defaults();
  }

  AutonomySettings _migrateV0toV1(Map<String, dynamic> data) {
    final sanitized = _sanitizeV0Data(data);
    return _decodeSettings(sanitized);
  }

  Map<String, dynamic> _sanitizeV0Data(Map<String, dynamic> data) {
    final result = <String, dynamic>{};
    for (final entry in data.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key == 'schemaVersion' || key == 'settings') continue;
      if (value is String) {
        result[key] = _sanitizeString(value);
      } else if (value is Map) {
        result[key] = _sanitizeV0Data(value.cast<String, dynamic>());
      } else {
        result[key] = value;
      }
    }
    return result;
  }

  String _sanitizeString(String value) {
    return value
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  AutonomySettings _decodeSettings(Map<String, dynamic> data) {
    try {
      final modeStr = data['mode'] as String? ?? 'manual';
      final mode = AutonomyMode.values.firstWhere(
        (m) => m.name == modeStr,
        orElse: () => AutonomyMode.manual,
      );

      final editableOpsRaw =
          (data['editableOperations'] as List<dynamic>?)?.cast<String>() ?? [];
      final editableOps = <AutonomyOperation>{};
      for (final name in editableOpsRaw) {
        final op = AutonomyOperation.values.where((o) => o.name == name);
        if (op.isNotEmpty) editableOps.add(op.first);
      }

      final policiesRaw =
          (data['operationPolicies'] as Map<String, dynamic>?) ?? {};
      final policies = <AutonomyOperation, ApprovalPolicy>{};
      for (final entry in policiesRaw.entries) {
        final op = AutonomyOperation.values.where((o) => o.name == entry.key);
        if (op.isNotEmpty) {
          final policyName = entry.value as String? ?? 'requireApproval';
          final policy = ApprovalPolicy.values.firstWhere(
            (p) => p.name == policyName,
            orElse: () => ApprovalPolicy.requireApproval,
          );
          policies[op.first] = policy;
        }
      }

      final budgetJson = data['budget'] as Map<String, dynamic>?;
      final budget = _decodeBudget(budgetJson);

      final isImmutable = data['isImmutableSettings'] as bool? ?? false;

      final sanitizedSettings = AutonomySettings(
        mode: mode,
        editableOperations: editableOps,
        operationPolicies: policies,
        budget: budget,
        isImmutableSettings: isImmutable,
      );

      return _clampBudget(sanitizedSettings);
    } catch (e) {
      return AutonomySettings.defaults();
    }
  }

  AutonomyBudget _decodeBudget(Map<String, dynamic>? json) {
    if (json == null) return const AutonomyBudget();
    try {
      final clamped = AutonomyBudget(
        maxTasksPerRun: _clamp(_toInt(json['maxTasksPerRun']), 1, 1000, 10),
        maxStepsPerTask: _clamp(_toInt(json['maxStepsPerTask']), 1, 1000, 12),
        maxFixAttempts: _clamp(_toInt(json['maxFixAttempts']), 0, 10, 2),
        maxRunMinutes: _clamp(_toInt(json['maxRunMinutes']), 1, 1440, 60),
      );
      return clamped;
    } catch (e) {
      return const AutonomyBudget();
    }
  }

  int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }

  int _clamp(int? value, int min, int max, int defaultValue) {
    if (value == null) return defaultValue;
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  AutonomySettings _clampBudget(AutonomySettings settings) {
    final b = settings.budget;
    final clampedBudget = AutonomyBudget(
      maxTasksPerRun: _clamp(b.maxTasksPerRun, 1, 1000, 10),
      maxStepsPerTask: _clamp(b.maxStepsPerTask, 1, 1000, 12),
      maxFixAttempts: _clamp(b.maxFixAttempts, 0, 10, 2),
      maxRunMinutes: _clamp(b.maxRunMinutes, 1, 1440, 60),
    );
    return settings.copyWith(budget: clampedBudget);
  }

  bool validateEnum(String enumName, String value) {
    switch (enumName) {
      case 'AutonomyMode':
        return AutonomyMode.values.any((m) => m.name == value);
      case 'ApprovalPolicy':
        return ApprovalPolicy.values.any((p) => p.name == value);
      case 'AutonomyOperation':
        return AutonomyOperation.values.any((o) => o.name == value);
      default:
        return false;
    }
  }

  String encodeToJsonString(AutonomySettings settings) {
    final map = encode(settings);
    return _mapToJsonString(map);
  }

  String _mapToJsonString(Map<String, dynamic> map) {
    final buffer = StringBuffer();
    buffer.write('{');
    var first = true;
    for (final entry in map.entries) {
      if (!first) buffer.write(',');
      first = false;
      buffer.write('"${entry.key}":');
      final value = entry.value;
      if (value is String) {
        buffer.write('"$value"');
      } else if (value is List) {
        buffer.write('[');
        var listFirst = true;
        for (final item in value) {
          if (!listFirst) buffer.write(',');
          listFirst = false;
          if (item is String) {
            buffer.write('"$item"');
          } else {
            buffer.write('$item');
          }
        }
        buffer.write(']');
      } else if (value is Map) {
        buffer.write(_mapToJsonString(value.cast<String, dynamic>()));
      } else {
        buffer.write('$value');
      }
    }
    buffer.write('}');
    return buffer.toString();
  }
}
