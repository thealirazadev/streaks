import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/date_utils.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';
import 'package:streaks/features/streaks/domain/streak.dart';
import 'package:streaks/features/streaks/domain/streak_calculator.dart';

// July 2026: Monday 6, 13, 20 and 27; Thursday 16 and 23.
final Schedule mondays = Schedule.fromWeekdays([DateTime.monday]);
final Schedule weekdays = Schedule.fromWeekdays([
  DateTime.monday,
  DateTime.tuesday,
  DateTime.wednesday,
  DateTime.thursday,
  DateTime.friday,
]);

ScheduleTimeline timeline(List<(int, Schedule)> changes) => ScheduleTimeline([
  for (final (from, schedule) in changes)
    ScheduleChange(effectiveFrom: from, mask: schedule.mask),
]);

void main() {
  test('maskOn gives the schedule in force on each day', () {
    final history = timeline([
      (scheduleSinceStartKey, mondays),
      (20260720, weekdays),
      (20260727, Schedule.everyDay),
    ]);

    expect(history.maskOn(20200101), mondays.mask);
    expect(history.maskOn(20260719), mondays.mask);
    expect(history.maskOn(20260720), weekdays.mask);
    expect(history.maskOn(20260726), weekdays.mask);
    expect(history.maskOn(20260727), Schedule.everyDay.mask);
    expect(ScheduleTimeline(const []).maskOn(20260727), 0);
  });

  group('computeStreaks over a schedule history', () {
    test('adding days to a schedule keeps the streak built before', () {
      // Done every Monday for three weeks, then switched to every day on
      // Monday 27 and done that day. Before the switch, the Tuesdays to
      // Sundays were not scheduled, so they must not break the run.
      final completed = {20260706, 20260713, 20260720, 20260727};
      final history = timeline([
        (scheduleSinceStartKey, mondays),
        (20260727, Schedule.everyDay),
      ]);

      final result = computeStreaks(
        completedDayKeys: completed,
        schedule: history,
        todayKey: 20260727,
      );

      expect(result, const StreakResult(current: 4, longest: 4));
      // Judging the whole history by today's schedule, as before, turns
      // the old Tuesdays to Sundays into misses.
      expect(
        computeStreaks(
          completedDayKeys: completed,
          schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
          todayKey: 20260727,
        ),
        const StreakResult(current: 1, longest: 1),
      );
    });

    test('removing days from a schedule does not forgive past misses', () {
      // Every day from Monday 6 to Friday 17 except Saturday 11 and
      // Sunday 12, which were scheduled then. Weekdays only from Monday 20.
      final completed = {
        for (var day = 6; day <= 17; day++)
          if (day != 11 && day != 12) 20260700 + day,
      };
      final history = timeline([
        (scheduleSinceStartKey, Schedule.everyDay),
        (20260720, weekdays),
      ]);

      final result = computeStreaks(
        completedDayKeys: completed,
        schedule: history,
        todayKey: 20260720,
      );

      // Mon 13 to Fri 17, then Sat 18 and Sun 19 were still scheduled and
      // missed, so today's run is broken. The weekend of 11 and 12 still
      // splits the history into runs of 5.
      expect(result, const StreakResult(current: 0, longest: 5));
    });

    test('a run continues across a schedule change', () {
      // Weekdays from Mon 13 to Fri 17, then every day from Sat 18.
      final completed = {for (var day = 13; day <= 21; day++) 20260700 + day};
      final history = timeline([
        (scheduleSinceStartKey, weekdays),
        (20260718, Schedule.everyDay),
      ]);

      final result = computeStreaks(
        completedDayKeys: completed,
        schedule: history,
        todayKey: 20260721,
      );

      expect(result, const StreakResult(current: 9, longest: 9));
    });

    test('a change made today keeps the grace for an unmarked today', () {
      final history = timeline([
        (scheduleSinceStartKey, mondays),
        (20260723, Schedule.everyDay),
      ]);

      final result = computeStreaks(
        completedDayKeys: {20260713, 20260720},
        schedule: history,
        todayKey: 20260723,
      );

      expect(result, const StreakResult(current: 2, longest: 2));
    });

    test('a completion on a day that was unscheduled then is ignored', () {
      // Wednesday 15 was not scheduled while the habit was Mondays only.
      final history = timeline([
        (scheduleSinceStartKey, mondays),
        (20260720, Schedule.everyDay),
      ]);

      final result = computeStreaks(
        completedDayKeys: {20260713, 20260715, 20260720},
        schedule: history,
        todayKey: 20260720,
      );

      expect(result, const StreakResult(current: 2, longest: 2));
    });

    test('a period with no scheduled days neither breaks nor extends', () {
      final history = timeline([
        (scheduleSinceStartKey, Schedule.everyDay),
        (20260701, Schedule.none),
        (20260720, Schedule.everyDay),
      ]);

      final result = computeStreaks(
        completedDayKeys: {20260629, 20260630, 20260710, 20260720},
        schedule: history,
        todayKey: 20260720,
      );

      expect(result, const StreakResult(current: 3, longest: 3));
    });

    test('a history with no scheduled day at all yields zero', () {
      expect(
        computeStreaks(
          completedDayKeys: {20260720},
          schedule: ScheduleTimeline(const []),
          todayKey: 20260720,
        ),
        StreakResult.zero,
      );
      expect(
        computeStreaks(
          completedDayKeys: {20260720},
          schedule: timeline([
            (scheduleSinceStartKey, Schedule.none),
            (20260710, Schedule.none),
          ]),
          todayKey: 20260720,
        ),
        StreakResult.zero,
      );
    });

    test('the earliest schedule also covers days before it', () {
      final history = timeline([(20260720, Schedule.everyDay)]);

      final result = computeStreaks(
        completedDayKeys: {20260718, 20260719, 20260720},
        schedule: history,
        todayKey: 20260720,
      );

      expect(result, const StreakResult(current: 3, longest: 3));
    });
  });

  group('ScheduleTimeline', () {
    test('orders changes and keeps the last one given for a day', () {
      final history = ScheduleTimeline(const [
        ScheduleChange(effectiveFrom: 20260720, mask: 0x01),
        ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: 0x7F),
        ScheduleChange(effectiveFrom: 20260720, mask: 0x1F),
      ]);

      expect(history.changes, const [
        ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: 0x7F),
        ScheduleChange(effectiveFrom: 20260720, mask: 0x1F),
      ]);
    });
  });

  group('computeStreaks over a history matches a day-by-day walk', () {
    test('on random histories and schedule changes', () {
      final random = Random(20260723);
      for (var trial = 0; trial < 400; trial++) {
        final today = DateTime(2025, 1, 1 + random.nextInt(365));
        final span = 1 + random.nextInt(150);
        final density = random.nextDouble();
        final completed = <int>{
          for (var back = -3; back < span; back++)
            if (random.nextDouble() < density)
              dayKey(DateTime(today.year, today.month, today.day - back)),
        };
        // Zero masks are allowed so that empty periods are covered too.
        final changes = <ScheduleChange>[
          ScheduleChange(
            effectiveFrom: scheduleSinceStartKey,
            mask: random.nextInt(0x80),
          ),
          for (var i = random.nextInt(5); i > 0; i--)
            ScheduleChange(
              effectiveFrom: dayKey(
                DateTime(
                  today.year,
                  today.month,
                  today.day - random.nextInt(span + 5),
                ),
              ),
              mask: random.nextInt(0x80),
            ),
        ];
        final history = ScheduleTimeline(changes);
        final todayKey = dayKey(today);
        expect(
          computeStreaks(
            completedDayKeys: completed,
            schedule: history,
            todayKey: todayKey,
          ),
          _walkEveryDay(completed, history, todayKey),
          reason: 'history $history, today $todayKey, completed $completed',
        );
      }
    });
  });
}

/// The schedule [history] applies on [key]: the latest change effective on
/// or before it, or the earliest change for days before every change.
Schedule _scheduleOn(ScheduleTimeline history, int key) {
  var mask = history.changes.first.mask;
  for (final change in history.changes) {
    if (change.effectiveFrom <= key) {
      mask = change.mask;
    }
  }
  return Schedule(mask);
}

/// Reference implementation: steps one calendar day at a time, judging
/// each day by the schedule in force on it.
StreakResult _walkEveryDay(
  Set<int> completed,
  ScheduleTimeline history,
  int todayKey,
) {
  final pastCompleted = completed.where((key) => key <= todayKey).toSet();
  if (pastCompleted.isEmpty) {
    return StreakResult.zero;
  }
  final first = pastCompleted.reduce(min);
  bool scheduled(DateTime day) =>
      _scheduleOn(history, dayKey(day)).isScheduled(day.weekday);

  var current = 0;
  // Nothing before the first completion can extend the streak, and a
  // scheduled day there would only stop it, so the walk can end there.
  for (
    var cursor = dateFromDayKey(todayKey);
    dayKey(cursor) >= first;
    cursor = previousDay(cursor)
  ) {
    final key = dayKey(cursor);
    if (!scheduled(cursor)) continue;
    if (completed.contains(key)) {
      current++;
    } else if (key != todayKey) {
      break;
    }
  }
  var longest = 0;
  var running = 0;
  for (final day in dateRange(
    dateFromDayKey(first),
    dateFromDayKey(todayKey),
  )) {
    if (!scheduled(day)) continue;
    running = completed.contains(dayKey(day)) ? running + 1 : 0;
    longest = max(longest, running);
  }
  return StreakResult(current: current, longest: longest);
}
