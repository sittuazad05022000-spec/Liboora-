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
    return AutonomyBudget(
      maxTasksPerRun: json['maxTasksPerRun'] as int? ?? 10,
      maxStepsPerTask: json['maxStepsPerTask'] as int? ?? 12,
      maxFixAttempts: json['maxFixAttempts'] as int? ?? 2,
      maxRunMinutes: json['maxRunMinutes'] as int? ?? 60,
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
