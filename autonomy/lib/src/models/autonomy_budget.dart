class AutonomyBudget {
  final int maxTasksPerRun;
  final int maxStepsPerTask;
  final int maxFixAttempts;
  final int maxRunMinutes;

  const AutonomyBudget({
    this.maxTasksPerRun = 10,
    this.maxStepsPerTask = 12,
    this.maxFixAttempts = 2,
    this.maxRunMinutes = 60,
  });

  AutonomyBudget copyWith({
    int? maxTasksPerRun,
    int? maxStepsPerTask,
    int? maxFixAttempts,
    int? maxRunMinutes,
  }) {
    return AutonomyBudget(
      maxTasksPerRun: maxTasksPerRun ?? this.maxTasksPerRun,
      maxStepsPerTask: maxStepsPerTask ?? this.maxStepsPerTask,
      maxFixAttempts: maxFixAttempts ?? this.maxFixAttempts,
      maxRunMinutes: maxRunMinutes ?? this.maxRunMinutes,
    );
  }

  Map<String, dynamic> toJson() => {
        'maxTasksPerRun': maxTasksPerRun,
        'maxStepsPerTask': maxStepsPerTask,
        'maxFixAttempts': maxFixAttempts,
        'maxRunMinutes': maxRunMinutes,
      };

  factory AutonomyBudget.fromJson(Map<String, dynamic> json) {
    int read(String key, int fallback) {
      final value = json[key];
      if (value is num) return value.toInt();
      return fallback;
    }

    return AutonomyBudget(
      maxTasksPerRun: read('maxTasksPerRun', 10),
      maxStepsPerTask: read('maxStepsPerTask', 12),
      maxFixAttempts: read('maxFixAttempts', 2),
      maxRunMinutes: read('maxRunMinutes', 60),
    );
  }

  static const AutonomyBudget defaultBudget = AutonomyBudget();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AutonomyBudget &&
          runtimeType == other.runtimeType &&
          maxTasksPerRun == other.maxTasksPerRun &&
          maxStepsPerTask == other.maxStepsPerTask &&
          maxFixAttempts == other.maxFixAttempts &&
          maxRunMinutes == other.maxRunMinutes;

  @override
  int get hashCode =>
      maxTasksPerRun.hashCode ^
      maxStepsPerTask.hashCode ^
      maxFixAttempts.hashCode ^
      maxRunMinutes.hashCode;
}
