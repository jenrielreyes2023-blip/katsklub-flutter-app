import 'dart:math' as math;

/// Charm needed for each level, starting at level 1. Charm comes from the
/// gifts someone receives and shows how popular they are. Same steps as WePlay,
/// except that level 1 starts at 0 so that everyone has a badge.
const List<int> charmLevelStarts = [
  0, 4000, 12000, 30000, 80000, 160000, 300000, 500000, 1000000, 2000000, //
  3500000, 6000000, 8500000, 12000000, 16000000, 26000000, 48000000,
  86000000, 120000000, 240000000, 360000000,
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
