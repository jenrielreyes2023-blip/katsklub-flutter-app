enum TaskState { open, claimable, done }

TaskState _readState(Object? value) => switch (value) {
      'claimable' => TaskState.claimable,
      'done' => TaskState.done,
      _ => TaskState.open,
    };

int _readInt(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

List<T> _readList<T>(Object? value, T Function(Map<String, dynamic>) read) => [
      if (value is List)
        for (final item in value)
          if (item is Map<String, dynamic>) read(item),
    ];

/// A Daily or Growth task as the server sees it.
class TaskItem {
  const TaskItem({
    required this.key,
    required this.title,
    required this.description,
    required this.unit,
    required this.target,
    required this.progress,
    required this.coins,
    required this.exp,
    required this.points,
    required this.go,
    required this.state,
  });

  factory TaskItem.fromJson(Map<String, dynamic> json) => TaskItem(
        key: '${json['key'] ?? ''}',
        title: '${json['title'] ?? ''}',
        description: '${json['description'] ?? ''}',
        unit: '${json['unit'] ?? ''}',
        target: _readInt(json['target']),
        progress: _readInt(json['progress']),
        coins: _readInt(json['coins']),
        exp: _readInt(json['exp']),
        points: _readInt(json['points']),
        go: '${json['go'] ?? ''}',
        state: _readState(json['state']),
      );

  final String key;
  final String title;
  final String description;
  final String unit;
  final int target;
  final int progress;
  final int coins;
  final int exp;
  final int points;

  /// Page the Go button opens. Unknown pages get no button.
  final String go;
  final TaskState state;
}

/// Opened with today's activeness points.
class TaskChest {
  const TaskChest({
    required this.key,
    required this.points,
    required this.coins,
    required this.state,
  });

  factory TaskChest.fromJson(Map<String, dynamic> json) => TaskChest(
        key: '${json['key'] ?? ''}',
        points: _readInt(json['points']),
        coins: _readInt(json['coins']),
        state: _readState(json['state']),
      );

  final String key;
  final int points;
  final int coins;
  final TaskState state;
}

class TaskStatus {
  const TaskStatus({
    required this.nextResetAt,
    required this.exp,
    required this.points,
    required this.maxPoints,
    required this.daily,
    required this.chests,
    required this.growth,
  });

  factory TaskStatus.fromJson(Map<String, dynamic> json) => TaskStatus(
        nextResetAt: DateTime.tryParse('${json['nextResetAt']}'),
        exp: _readInt(json['exp']),
        points: _readInt(json['points']),
        maxPoints: _readInt(json['maxPoints']),
        daily: _readList(json['daily'], TaskItem.fromJson),
        chests: _readList(json['chests'], TaskChest.fromJson),
        growth: _readList(json['growth'], TaskItem.fromJson),
      );

  final DateTime? nextResetAt;
  final int exp;
  final int points;
  final int maxPoints;
  final List<TaskItem> daily;
  final List<TaskChest> chests;
  final List<TaskItem> growth;

  bool get hasDailyClaim =>
      daily.any((t) => t.state == TaskState.claimable) ||
      chests.any((c) => c.state == TaskState.claimable);

  bool get hasGrowthClaim => growth.any((t) => t.state == TaskState.claimable);

  bool get hasClaim => hasDailyClaim || hasGrowthClaim;
}

class TaskReward {
  const TaskReward({required this.coins, required this.exp});

  final int coins;
  final int exp;
}

/// A badge that can be earned, and how far the person is.
class BadgeGoal {
  const BadgeGoal({
    required this.key,
    required this.title,
    required this.description,
    required this.unit,
    required this.target,
    required this.progress,
    required this.days,
    required this.go,
    required this.expiresAt,
  });

  factory BadgeGoal.fromJson(Map<String, dynamic> json) => BadgeGoal(
        key: '${json['key'] ?? ''}',
        title: '${json['title'] ?? ''}',
        description: '${json['description'] ?? ''}',
        unit: '${json['unit'] ?? ''}',
        target: _readInt(json['target']),
        progress: _readInt(json['progress']),
        days: _readInt(json['days']),
        go: '${json['go'] ?? ''}',
        expiresAt: DateTime.tryParse('${json['expiresAt']}'),
      );

  static List<BadgeGoal> listFrom(Object? value) =>
      _readList(value, BadgeGoal.fromJson);

  final String key;
  final String title;
  final String description;
  final String unit;
  final int target;
  final int progress;

  /// How long it stays on the profile.
  final int days;
  final String go;

  /// When it leaves the profile, or null when the person does not have it.
  final DateTime? expiresAt;

  Duration? timeLeft(DateTime now) {
    final left = expiresAt?.difference(now);
    return left == null || left <= Duration.zero ? null : left;
  }
}
