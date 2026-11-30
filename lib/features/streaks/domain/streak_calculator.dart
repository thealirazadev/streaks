import 'package:streaks/core/constants.dart';
import 'package:streaks/features/streaks/domain/streak.dart';

/// Computes a habit's current and longest streak from its completed day
/// keys and weekly schedule.
///
/// Pure function: no I/O, no `DateTime.now()`. [todayKey] is injected by
/// the caller (see `core/date_utils.dart#todayKey`), which makes date
/// rollover and timezone behavior fully unit-testable.
///
/// Rules (see `docs/decisions.md`, decision 4):
/// - Only scheduled weekdays count; a non-scheduled day neither breaks nor
///   extends a streak.
/// - The current streak walks backward from today. An incomplete *today*
///   that is scheduled does not break the streak (the day may still be
///   completed before it ends); it is simply not counted. An incomplete
///   scheduled day before today stops the walk.
/// - The longest streak is the longest run of consecutive scheduled,
///   completed days anywhere from the first completion through today.
/// - A habit with no scheduled days at all (an empty schedule) always
///   yields a zero streak.
/// - Completions after today, and keys that are not a real calendar date
///   (such as `20260230`), are ignored.
///
/// Cost is proportional to the number of completions, not to the number of
/// calendar days they span: each key becomes an integer day number once,
/// and two completions belong to the same run exactly when no scheduled day
/// lies between them. A history of several years therefore costs the same
/// per rebuild as its completion count, and an old or stray key does not
/// make the calculation walk every day back to it.
StreakResult computeStreaks({
  required Set<int> completedDayKeys,
  required int scheduleMask,
  required int todayKey,
}) {
  // Only bits 0 (Monday) to 6 (Sunday) mean anything. A mask with none of
  // them set has no scheduled day, whatever its higher bits say.
  final weekMask = scheduleMask & everyDayScheduleMask;
  if (weekMask == 0) {
    return StreakResult.zero;
  }
  final today = _dayNumber(todayKey);
  if (today == null) {
    return StreakResult.zero;
  }
  final schedule = _WeekSchedule(weekMask);

  final days = <int>[
    for (final key in completedDayKeys)
      if (_dayNumber(key) case final day?)
        if (day <= today && schedule.isScheduled(day)) day,
  ]..sort();

  return StreakResult(
    current: _currentStreak(days, schedule, today),
    longest: _longestStreak(days, schedule),
  );
}

/// [days] are the scheduled, completed day numbers up to [today], sorted
/// ascending and free of duplicates.
int _currentStreak(List<int> days, _WeekSchedule schedule, int today) {
  var index = days.length - 1;
  var expected = schedule.isScheduled(today)
      ? today
      : schedule.previousScheduled(today);
  if (expected == today && (index < 0 || days[index] != today)) {
    // A scheduled today that is not done yet is skipped, not a break.
    expected = schedule.previousScheduled(today);
  }
  var streak = 0;
  while (index >= 0 && days[index] == expected) {
    streak++;
    index--;
    expected = schedule.previousScheduled(expected);
  }
  return streak;
}

/// See [_currentStreak] for the shape of [days].
int _longestStreak(List<int> days, _WeekSchedule schedule) {
  var longest = 0;
  var running = 0;
  int? previous;
  for (final day in days) {
    final continues =
        previous != null && schedule.previousScheduled(day) == previous;
    running = continues ? running + 1 : 1;
    if (running > longest) {
      longest = running;
    }
    previous = day;
  }
  return longest;
}

/// Converts a `yyyymmdd` day key to a day number (days since 1 January
/// 1970), or null when [key] is not a real calendar date.
///
/// Uses UTC, which has no daylight-saving changes, so consecutive calendar
/// days are exactly one day number apart whatever the device's time zone.
int? _dayNumber(int key) {
  final year = key ~/ 10000;
  final month = (key ~/ 100) % 100;
  final day = key % 100;
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
}

/// A weekly schedule addressed by day number rather than by `DateTime`.
class _WeekSchedule {
  const _WeekSchedule(this.mask)
    : assert(mask > 0 && mask <= everyDayScheduleMask);

  /// Bit 0 = Monday .. bit 6 = Sunday, with at least one bit set.
  final int mask;

  /// Day number 0 (1 January 1970) was a Thursday, which is bit 3.
  static int _weekdayBit(int dayNumber) => (dayNumber + 3) % daysPerWeek;

  bool isScheduled(int dayNumber) => mask & (1 << _weekdayBit(dayNumber)) != 0;

  /// The closest scheduled day strictly before [dayNumber]. Always within a
  /// week, because at least one weekday is scheduled.
  int previousScheduled(int dayNumber) {
    for (var back = 1; back <= daysPerWeek; back++) {
      if (isScheduled(dayNumber - back)) {
        return dayNumber - back;
      }
    }
    throw StateError('A week schedule must have at least one day.');
  }
}
