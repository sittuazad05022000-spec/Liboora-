import 'dart:convert';

enum AuditEntryType {
  storageAnomaly,
  corruptionQuarantine,
  operationApproved,
  operationBlocked,
  approvalRequested,
  settingsChanged,
  budgetExceeded,
}

class AuditEntry {
  final DateTime timestamp;
  final AuditEntryType type;
  final String message;
  final Map<String, dynamic>? metadata;

  const AuditEntry({
    required this.timestamp,
    required this.type,
    required this.message,
    this.metadata,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'type': type.name,
        'message': message,
        'metadata': metadata,
      };

  factory AuditEntry.fromJson(Map<String, dynamic> json) {
    return AuditEntry(
      timestamp: json['timestamp'] != null
          ? DateTime.parse(json['timestamp'] as String)
          : DateTime.now(),
      type: AuditEntryType.values.firstWhere(
        (t) => t.name == json['type'],
        orElse: () => AuditEntryType.storageAnomaly,
      ),
      message: json['message'] as String? ?? '',
      metadata: json['metadata'] as Map<String, dynamic>?,
    );
  }

  String toJsonString() => jsonEncode(toJson());
}

class AuditLog {
  static const int maxEntries = 500;
  final List<AuditEntry> _entries = [];
  final void Function(AuditEntry)? onEntry;

  AuditLog({this.onEntry});

  List<AuditEntry> get entries => List.unmodifiable(_entries);

  int get count => _entries.length;

  void add(AuditEntry entry) {
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
    onEntry?.call(entry);
  }

  void recordStorageAnomaly(String message, {Map<String, dynamic>? metadata}) {
    add(AuditEntry(
      timestamp: DateTime.now(),
      type: AuditEntryType.storageAnomaly,
      message: message,
      metadata: metadata,
    ));
  }

  void recordCorruptionQuarantine(String rawPayload, String reason) {
    add(AuditEntry(
      timestamp: DateTime.now(),
      type: AuditEntryType.corruptionQuarantine,
      message: 'Corrupted data quarantined',
      metadata: {
        'rawPayload': rawPayload,
        'reason': reason,
      },
    ));
  }

  void recordOperationApproved(
    String operation,
    String details, {
    Map<String, dynamic>? metadata,
  }) {
    add(AuditEntry(
      timestamp: DateTime.now(),
      type: AuditEntryType.operationApproved,
      message: 'Operation approved: $operation',
      metadata: {
        'details': details,
        ...?metadata,
      },
    ));
  }

  void recordOperationBlocked(
    String operation,
    String reason, {
    Map<String, dynamic>? metadata,
  }) {
    add(AuditEntry(
      timestamp: DateTime.now(),
      type: AuditEntryType.operationBlocked,
      message: 'Operation blocked: $operation',
      metadata: {
        'reason': reason,
        ...?metadata,
      },
    ));
  }

  void recordApprovalRequested(
    String operation,
    String reason, {
    Map<String, dynamic>? metadata,
  }) {
    add(AuditEntry(
      timestamp: DateTime.now(),
      type: AuditEntryType.approvalRequested,
      message: 'Approval requested: $operation',
      metadata: {
        'reason': reason,
        ...?metadata,
      },
    ));
  }

  void recordSettingsChanged(Map<String, dynamic> changes) {
    add(AuditEntry(
      timestamp: DateTime.now(),
      type: AuditEntryType.settingsChanged,
      message: 'Settings changed',
      metadata: changes,
    ));
  }

  void recordBudgetExceeded(
    String budgetType,
    int current,
    int max, {
    Map<String, dynamic>? metadata,
  }) {
    add(AuditEntry(
      timestamp: DateTime.now(),
      type: AuditEntryType.budgetExceeded,
      message: 'Budget exceeded: $budgetType',
      metadata: {
        'current': current,
        'max': max,
        ...?metadata,
      },
    ));
  }

  List<Map<String, dynamic>> toJsonList() =>
      _entries.map((e) => e.toJson()).toList();
}
