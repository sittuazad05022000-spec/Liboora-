import '../models/autonomy_budget.dart';
import '../models/autonomy_enums.dart';
import '../models/autonomy_operation.dart';
import '../models/autonomy_settings.dart';
import '../models/mode_templates.dart';

class SettingsCodec {
  const SettingsCodec();

  static const int currentSchemaVersion = 1;
  static const int legacySchemaVersion = 0;

  Map<String, dynamic> encode(AutonomySettings settings) {
    return {
      'schemaVersion': currentSchemaVersion,
      'mode': settings.mode.name,
      'permissions': settings.editableOperations
          .where((op) => op.isEditable)
          .map((op) => op.name)
          .toList(),
      'approvals': _encodeApprovals(settings.operationPolicies),
      'budget': settings.budget.toJson(),
    };
  }

  AutonomySettings decode(Map<String, dynamic> data) {
    final version = _decodeVersion(data['schemaVersion']);
    if (version == legacySchemaVersion) {
      return _migrateV0(_sanitizeV0Data(data));
    }
    if (version == currentSchemaVersion) {
      return _decodeV1(data);
    }
    throw FormatException('Unsupported schema version: $version');
  }

  AutonomySettings _decodeV1(Map<String, dynamic> data) {
    final mode =
        data['mode'] == null ? AutonomyMode.manual : _parseMode(data['mode']);
    final permissionsRaw = data['permissions'];
    final editableOperations = permissionsRaw == null
        ? <AutonomyOperation>{}
        : _decodePermissions(permissionsRaw);
    final approvalsRaw = data['approvals'];
    final operationPolicies = approvalsRaw == null
        ? <AutonomyOperation, ApprovalPolicy>{}
        : _decodeApprovals(approvalsRaw);
    final budgetRaw = data['budget'];
    final budget = budgetRaw == null
        ? const AutonomyBudget()
        : _decodeBudget(_requireMap(budgetRaw, 'budget'));
    return AutonomySettings(
      mode: mode,
      editableOperations: Set.unmodifiable(editableOperations),
      operationPolicies: Map.unmodifiable(operationPolicies),
      budget: budget,
    );
  }

  AutonomySettings _migrateV0(Map<String, dynamic> data) {
    final mode =
        data['mode'] == null ? AutonomyMode.manual : _parseMode(data['mode']);
    final template = ModeTemplates.createSettingsForMode(mode);
    final permissionsRaw = data['permissions'];
    final editableOperations = permissionsRaw == null
        ? Set<AutonomyOperation>.of(template.editableOperations)
        : _decodePermissions(permissionsRaw);
    final approvalsRaw = data['approvals'];
    final operationPolicies = approvalsRaw == null
        ? Map<AutonomyOperation, ApprovalPolicy>.of(template.operationPolicies)
        : _decodeApprovals(approvalsRaw);
    final budgetRaw = data['budget'];
    final budget = budgetRaw == null
        ? template.budget
        : _decodeBudget(_requireMap(budgetRaw, 'budget'));
    return AutonomySettings(
      mode: mode,
      editableOperations: Set.unmodifiable(editableOperations),
      operationPolicies: Map.unmodifiable(operationPolicies),
      budget: budget,
    );
  }

  Map<String, dynamic> _sanitizeV0Data(Map<String, dynamic> data) {
    final result = <String, dynamic>{};
    for (final entry in data.entries) {
      final key = entry.key;
      if (key == 'schemaVersion' || key == 'settings') {
        continue;
      }
      result[key] = _sanitizeV0Value(entry.value);
    }
    return result;
  }

  dynamic _sanitizeV0Value(dynamic value) {
    if (value is String) return _sanitizeString(value);
    if (value is List) return value.map(_sanitizeV0Value).toList();
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is! String) continue;
        result[key] = _sanitizeV0Value(entry.value);
      }
      return result;
    }
    return value;
  }

  String _sanitizeString(String value) {
    return value
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  int _decodeVersion(dynamic value) {
    if (value == null) return legacySchemaVersion;
    if (value is! num) {
      throw FormatException('Invalid schemaVersion: $value');
    }
    return value.toInt();
  }

  AutonomyMode _parseMode(dynamic value) {
    if (value is String) {
      for (final mode in AutonomyMode.values) {
        if (mode.name == value) return mode;
      }
    }
    throw FormatException('Invalid autonomy mode: $value');
  }

  Set<AutonomyOperation> _decodePermissions(dynamic raw) {
    if (raw is! List) {
      throw const FormatException('permissions must be a list');
    }
    final result = <AutonomyOperation>{};
    for (final entry in raw) {
      if (entry is! String) continue;
      final op = _operationByName(entry);
      if (op == null || !op.isEditable) continue;
      result.add(op);
    }
    return result;
  }

  Map<AutonomyOperation, ApprovalPolicy> _decodeApprovals(dynamic raw) {
    if (raw is! Map) {
      throw const FormatException('approvals must be a map');
    }
    final result = <AutonomyOperation, ApprovalPolicy>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) continue;
      final op = _operationByName(key);
      if (op == null || !op.isEditable) continue;
      result[op] = _parsePolicy(entry.value);
    }
    return result;
  }

  AutonomyOperation? _operationByName(String name) {
    for (final op in AutonomyOperation.values) {
      if (op.name == name) return op;
    }
    return null;
  }

  ApprovalPolicy _parsePolicy(dynamic value) {
    if (value is String) {
      for (final policy in ApprovalPolicy.values) {
        if (policy.name == value) return policy;
      }
    }
    return ApprovalPolicy.requireApproval;
  }

  Map<String, dynamic> _requireMap(dynamic value, String field) {
    if (value is! Map) {
      throw FormatException('$field must be a map');
    }
    final result = <String, dynamic>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is! String) continue;
      result[key] = entry.value;
    }
    return result;
  }

  AutonomyBudget _decodeBudget(Map<String, dynamic> json) {
    return AutonomyBudget(
      maxTasksPerRun: _decodeBudgetValue(json['maxTasksPerRun'], 1, 1000, 10),
      maxStepsPerTask: _decodeBudgetValue(json['maxStepsPerTask'], 1, 1000, 12),
      maxFixAttempts: _decodeBudgetValue(json['maxFixAttempts'], 0, 10, 2),
      maxRunMinutes: _decodeBudgetValue(json['maxRunMinutes'], 1, 1440, 60),
    );
  }

  int _decodeBudgetValue(dynamic value, int min, int max, int defaultValue) {
    if (value == null) return defaultValue;
    if (value is! num) {
      throw FormatException('Budget value must be numeric: $value');
    }
    return _clamp(value.toInt(), min, max);
  }

  int _clamp(int value, int min, int max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  Map<String, String> _encodeApprovals(
    Map<AutonomyOperation, ApprovalPolicy> policies,
  ) {
    final result = <String, String>{};
    policies.forEach((op, policy) {
      if (!op.isEditable) return;
      result[op.name] = policy.name;
    });
    return result;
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
