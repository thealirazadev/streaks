import 'package:streaks/core/constants.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';
import 'package:streaks/features/streaks/domain/streak.dart';

/// Computes a habit's current and longest streak from its completed day
/// keys and the history of its weekly schedule.
///
/// Pure function: no I/O, no `DateTime.now()`. [todayKey] is injected by
/// the caller (see `core/date_utils.dart#todayKey`), which makes date
/// rollover and timezone behavior fully unit-testable.
///
/// Rules (see `docs/decisions.md`, decision 4):
/// - Only scheduled weekdays count; a non-scheduled day neither breaks nor
///   extends a streak.
/// - Each day is judged by the schedule in force on that day (see
///   [ScheduleTimeline]), so editing a habit's schedule changes how days
///   from the edit onward are judged and leaves earlier days as they were.
/// - The current streak walks backward from today. An incomplete *today*
///   that is scheduled does not break the streak (the day may still be
///   completed before it ends); it is simply not counted. An incomplete
///   scheduled day before today stops the walk.
/// - The longest streak is the longest run of consecutive scheduled,
///   completed days anywhere from the first completion through today.
/// - A habit with no scheduled days at all (an empty schedule, or an empty
///   timeline) always yields a zero streak. A period whose schedule has no
///   days is skipped like an unscheduled day.
/// - Completions after today, and keys that are not a real calendar date
///   (such as `20260230`), are ignored.
///
/// Cost is proportional to the number of completions, not to the number of
/// calendar days they span: each key becomes an integer day number once,
/// and two completions belong to the same run exactly when no scheduled day
/// lies between them. Finding the previous scheduled day looks at most a
/// week into each schedule period, so schedule changes add cost per change,
/// not per day. A history of several years therefore costs the same per
/// rebuild as its completion count, and an old or stray key does not make
/// the calculation walk every day back to it.
StreakResult computeStreaks({
  required Set<int> completedDayKeys,
  required ScheduleTimeline schedule,
  required int todayKey,
}) {
  final today = _dayNumber(todayKey);
  if (today == null) {
    return StreakResult.zero;
  }
  final timeline = _Timeline.from(schedule);
  if (timeline == null) {
    return StreakResult.zero;
  }

  final days = <int>[
    for (final key in completedDayKeys)
      if (_dayNumber(key) case final day?)
        if (day <= today && timeline.isScheduled(day)) day,
  ]..sort();

  return StreakResult(
    current: _currentStreak(days, timeline, today),
    longest: _longestStreak(days, timeline),
  );
}

/// [days] are the scheduled, completed day numbers up to [today], sorted
/// ascending and free of duplicates.
int _currentStreak(List<int> days, _Timeline schedule, int today) {
  var index = days.length - 1;
  int? expected = schedule.isScheduled(today)
      ? today
      : schedule.previousScheduled(today);
  if (expected == today && (index < 0 || days[index] != today)) {
    // A scheduled today that is not done yet is skipped, not a break.
    expected = schedule.previousScheduled(today);
  }
  var streak = 0;
  while (expected != null && index >= 0 && days[index] == expected) {
    streak++;
    index--;
    expected = schedule.previousScheduled(expected);
  }
  return streak;
}

/// See [_currentStreak] for the shape of [days].
int _longestStreak(List<int> days, _Timeline schedule) {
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

/// A [ScheduleTimeline] addressed by day number rather than by day key.
///
/// The timeline is split into segments, each starting on the day its
/// schedule took effect and running until the next one starts. The first
/// segment also covers every earlier day.
class _Timeline {
  _Timeline._(this._starts, this._masks);

  /// Null when no segment schedules any weekday, so nothing can count.
  static _Timeline? from(ScheduleTimeline timeline) {
    final starts = <int>[];
    final masks = <int>[];
    for (final change in timeline.changes) {
      final int start;
      if (change.effectiveFrom == scheduleSinceStartKey) {
        start = _beginning;
      } else if (_dayNumber(change.effectiveFrom) case final day?) {
        start = day;
      } else {
        continue;
      }
      // Only bits 0 (Monday) to 6 (Sunday) mean anything.
      starts.add(start);
      masks.add(change.mask & everyDayScheduleMask);
    }
    if (masks.every((mask) => mask == 0)) {
      return null;
    }
    // Changes arrive in day key order, which is also day number order.
    starts[0] = _beginning;
    return _Timeline._(starts, masks);
  }

  /// Start of the first segment: earlier than any real day number.
  static const int _beginning = -0x7FFFFFFF;

  /// Ascending; [_starts] first element is [_beginning].
  final List<int> _starts;

  /// Bit 0 = Monday .. bit 6 = Sunday, per segment. May be zero.
  final List<int> _masks;

  /// Day number 0 (1 January 1970) was a Thursday, which is bit 3.
  static int _weekdayBit(int dayNumber) => (dayNumber + 3) % daysPerWeek;

  static bool _hasDay(int mask, int dayNumber) =>
      mask & (1 << _weekdayBit(dayNumber)) != 0;

  /// Index of the segment that contains [dayNumber].
  int _segmentOf(int dayNumber) {
    var low = 0;
    var high = _starts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (_starts[mid] <= dayNumber) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }

  bool isScheduled(int dayNumber) =>
      _hasDay(_masks[_segmentOf(dayNumber)], dayNumber);

  /// The closest scheduled day strictly before [dayNumber], judged by the
  /// schedule in force on each day, or null when there is none. Looks at
  /// most a week into each segment, so the cost follows the number of
  /// schedule changes, not the number of days between them.
  int? previousScheduled(int dayNumber) {
    var day = dayNumber - 1;
    var segment = _segmentOf(day);
    while (true) {
      final start = _starts[segment];
      final mask = _masks[segment];
      if (mask != 0) {
        for (var back = 0; back < daysPerWeek; back++) {
          final candidate = day - back;
          if (candidate < start) {
            break;
          }
          if (_hasDay(mask, candidate)) {
            return candidate;
          }
        }
      }
      if (segment == 0) {
        return null;
      }
      day = start - 1;
      segment--;
    }
  }
}
