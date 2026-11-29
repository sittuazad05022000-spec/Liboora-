import 'autonomy_budget.dart';
import 'autonomy_enums.dart';
import 'autonomy_operation.dart';

class AutonomySettings {
  final AutonomyMode mode;
  final Set<AutonomyOperation> editableOperations;
  final Map<AutonomyOperation, ApprovalPolicy> operationPolicies;
  final AutonomyBudget budget;
  final bool isImmutableSettings;

  const AutonomySettings({
    this.mode = AutonomyMode.manual,
    required this.editableOperations,
    required this.operationPolicies,
    this.budget = const AutonomyBudget(),
    this.isImmutableSettings = false,
  });

  factory AutonomySettings.defaults() {
    return AutonomySettings(
      mode: AutonomyMode.manual,
      editableOperations: const {AutonomyOperation.taskExecution},
      operationPolicies: {
        AutonomyOperation.taskExecution: ApprovalPolicy.notRequired,
      },
      budget: const AutonomyBudget(),
      isImmutableSettings: false,
    );
  }

  AutonomySettings copyWith({
    AutonomyMode? mode,
    Set<AutonomyOperation>? editableOperations,
    Map<AutonomyOperation, ApprovalPolicy>? operationPolicies,
    AutonomyBudget? budget,
    bool? isImmutableSettings,
  }) {
    return AutonomySettings(
      mode: mode ?? this.mode,
      editableOperations: editableOperations ?? this.editableOperations,
      operationPolicies: operationPolicies ?? this.operationPolicies,
      budget: budget ?? this.budget,
      isImmutableSettings: isImmutableSettings ?? this.isImmutableSettings,
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'editableOperations': editableOperations.map((o) => o.name).toList(),
        'operationPolicies': operationPolicies.map(
          (k, v) => MapEntry(k.name, v.name),
        ),
        'budget': budget.toJson(),
        'isImmutableSettings': isImmutableSettings,
      };

  factory AutonomySettings.fromJson(Map<String, dynamic> json) {
    final modeStr = json['mode'] as String? ?? 'manual';
    final mode = AutonomyMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => AutonomyMode.manual,
    );

    final editableOpsRaw =
        (json['editableOperations'] as List<dynamic>?)?.cast<String>() ?? [];
    final editableOps = <AutonomyOperation>{};
    for (final name in editableOpsRaw) {
      final op = AutonomyOperation.values.where((o) => o.name == name);
      if (op.isNotEmpty) editableOps.add(op.first);
    }

    final policiesRaw =
        (json['operationPolicies'] as Map<String, dynamic>?) ?? {};
    final policies = <AutonomyOperation, ApprovalPolicy>{};
    for (final entry in policiesRaw.entries) {
      final op = AutonomyOperation.values.where((o) => o.name == entry.key);
      if (op.isNotEmpty) {
        final policy = ApprovalPolicy.values.firstWhere(
          (p) => p.name == entry.value,
          orElse: () => ApprovalPolicy.requireApproval,
        );
        policies[op.first] = policy;
      }
    }

    final budgetJson = json['budget'] as Map<String, dynamic>?;
    final budget = budgetJson != null
        ? AutonomyBudget.fromJson(budgetJson)
        : const AutonomyBudget();

    return AutonomySettings(
      mode: mode,
      editableOperations: editableOps,
      operationPolicies: policies,
      budget: budget,
      isImmutableSettings: json['isImmutableSettings'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AutonomySettings &&
          runtimeType == other.runtimeType &&
          mode == other.mode &&
          editableOperations.length == other.editableOperations.length &&
          editableOperations.containsAll(other.editableOperations) &&
          operationPolicies.length == other.operationPolicies.length &&
          operationPolicies.entries
              .every((e) => other.operationPolicies[e.key] == e.value) &&
          budget == other.budget &&
          isImmutableSettings == other.isImmutableSettings;

  @override
  int get hashCode =>
      mode.hashCode ^
      editableOperations.hashCode ^
      operationPolicies.hashCode ^
      budget.hashCode ^
      isImmutableSettings.hashCode;
}
