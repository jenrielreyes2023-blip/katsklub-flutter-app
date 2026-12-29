import 'dart:math' as math;

/// Charm needed for each level, starting at level 1. Charm comes from the
/// gifts someone receives and shows how popular they are.
const List<int> charmLevelStarts = [
  0, 100, 300, 600, 1000, 2000, 3500, 5500, 8000, 11000, //
  15000, 20000, 26000, 33000, 41000, 50000, 60000, 72000, 85000, 100000,
  130000, 160000, 210000, 270000, 350000, 450000, 560000, 700000, 900000,
  1200000,
];

/// EXP needed for each Active level, starting at level 1. EXP comes from tasks.
final List<int> activeLevelStarts = List.unmodifiable(
  List.generate(50, (i) => 25 * (i + 1) * i),
);

int charmLevelFor(int charm) => _levelFor(charmLevelStarts, charm);

int activeLevelFor(int exp) => _levelFor(activeLevelStarts, exp);

int _levelFor(List<int> starts, int value) {
  var level = 1;
  while (level < starts.length && value >= starts[level]) {
    level++;
  }
  return level;
}

/// Where [value] is between its level and the next one.
class LevelProgress {
  LevelProgress(this.starts, this.value) : level = _levelFor(starts, value);

  final List<int> starts;
  final int value;
  final int level;

  bool get isMax => level >= starts.length;
  int get missing => isMax ? 0 : starts[level] - value;

  double get fraction {
    if (isMax) return 1;
    final from = starts[level - 1];
    return math.max(0, value - from) / (starts[level] - from);
  }
}
