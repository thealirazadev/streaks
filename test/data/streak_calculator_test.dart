import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/date_utils.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';
import 'package:streaks/features/streaks/domain/streak.dart';
import 'package:streaks/features/streaks/domain/streak_calculator.dart';

// Reference week used throughout (all in 2026, verified against the
// proleptic Gregorian calendar): Mon 13, Tue 14, Wed 15, Thu 16, Fri 17,
// Sat 18, Sun 19 July 2026. "Today" in most cases below is Thursday 16.
const int mon13 = 20260713;
const int tue14 = 20260714;
const int wed15 = 20260715;
const int thu16 = 20260716;
const int fri17 = 20260717;
const int fri10 = 20260710;
const int jul01 = 20260701;
const int jul02 = 20260702;
const int jul03 = 20260703;
const int jul04 = 20260704;
const int jul05 = 20260705;

void main() {
  group('computeStreaks', () {
    test('empty history yields zero for both streaks', () {
      final result = computeStreaks(
        completedDayKeys: {},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, StreakResult.zero);
    });

    test('a habit with no scheduled days always yields zero', () {
      final result = computeStreaks(
        completedDayKeys: {thu16, wed15, tue14},
        schedule: ScheduleTimeline.constant(Schedule.none.mask),
        todayKey: thu16,
      );
      expect(result, StreakResult.zero);
    });

    test('a single completed day yields current and longest of one', () {
      final result = computeStreaks(
        completedDayKeys: {thu16},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 1, longest: 1));
    });

    test('consecutive completed days accumulate the streak', () {
      final result = computeStreaks(
        completedDayKeys: {tue14, wed15, thu16},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 3, longest: 3));
    });

    test('a gap before the current run does not extend it, but sets '
        'the longest', () {
      final result = computeStreaks(
        completedDayKeys: {fri10, tue14, wed15, thu16},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 3, longest: 3));
    });

    test('non-scheduled weekend days do not break a weekday streak', () {
      final weekdays = Schedule.fromWeekdays([
        DateTime.monday,
        DateTime.tuesday,
        DateTime.wednesday,
        DateTime.thursday,
        DateTime.friday,
      ]);
      final result = computeStreaks(
        completedDayKeys: {fri10, mon13, tue14, wed15, thu16},
        schedule: ScheduleTimeline.constant(weekdays.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 5, longest: 5));
    });

    test('current and longest streak can diverge', () {
      final result = computeStreaks(
        completedDayKeys: {jul01, jul02, jul03, jul04, jul05, thu16},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 1, longest: 5));
    });

    test('an incomplete scheduled today does not break the prior streak', () {
      final result = computeStreaks(
        completedDayKeys: {tue14, wed15},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 2, longest: 2));
    });

    test('a scheduled but incomplete day before today breaks the streak', () {
      final result = computeStreaks(
        completedDayKeys: {wed15},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      // thu16 (today) is skipped-not-broken since it is incomplete; wed15
      // is completed and counts; tue14 is scheduled, incomplete, and is
      // not "today", so the backward walk halts there.
      expect(result.current, 1);
    });

    test('date rollover: streak survives one unmarked day then breaks', () {
      // Only wed15 was ever completed.
      final completed = {wed15};
      final schedule = Schedule.everyDay.mask;

      final sameDay = computeStreaks(
        completedDayKeys: completed,
        schedule: ScheduleTimeline.constant(schedule),
        todayKey: wed15,
      );
      expect(sameDay.current, 1);

      final nextDayGrace = computeStreaks(
        completedDayKeys: completed,
        schedule: ScheduleTimeline.constant(schedule),
        todayKey: thu16,
      );
      expect(nextDayGrace.current, 1, reason: 'unmarked today has grace');

      final twoDaysLater = computeStreaks(
        completedDayKeys: completed,
        schedule: ScheduleTimeline.constant(schedule),
        todayKey: fri17,
      );
      expect(
        twoDaysLater.current,
        0,
        reason: 'the grace day has itself passed unmarked',
      );
    });

    // The cases below cross the 2026 daylight-saving changes in zones such
    // as America/New_York (spring forward on Sunday 8 March, fall back on
    // Sunday 1 November). Stepping by a 24 hour Duration from local
    // midnight skips 8 March walking back and visits 1 November twice
    // walking forward. CI also runs this file under TZ=America/New_York.
    test('walking back over a spring-forward day does not skip it', () {
      final result = computeStreaks(
        completedDayKeys: {20260307, 20260309},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: 20260309,
      );
      expect(result, const StreakResult(current: 1, longest: 1));
    });

    test('walking forward over a fall-back day counts it once', () {
      final result = computeStreaks(
        completedDayKeys: {20261031, 20261101},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: 20261102,
      );
      expect(result, const StreakResult(current: 2, longest: 2));
    });

    test('a streak spanning both changes counts every day exactly once', () {
      final completed = <int>{
        for (var day = 1; day <= 31; day++) 20260300 + day,
      };
      final result = computeStreaks(
        completedDayKeys: completed,
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: 20260331,
      );
      expect(result, const StreakResult(current: 31, longest: 31));

      final autumn = <int>{
        for (var day = 1; day <= 31; day++) 20261000 + day,
        for (var day = 1; day <= 30; day++) 20261100 + day,
      };
      final autumnResult = computeStreaks(
        completedDayKeys: autumn,
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: 20261130,
      );
      expect(autumnResult, const StreakResult(current: 61, longest: 61));
    });

    test('streaks cross month and year boundaries', () {
      final result = computeStreaks(
        completedDayKeys: {20251230, 20251231, 20260101, 20260102},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: 20260102,
      );
      expect(result, const StreakResult(current: 4, longest: 4));
    });
  });

  group('computeStreaks edge cases', () {
    test('a mask with no weekday bits yields zero instead of hanging', () {
      // Bit 7 is outside the Monday..Sunday range, so no day is scheduled.
      // The previous day-by-day walk never found a day to stop on.
      final result = computeStreaks(
        completedDayKeys: {wed15, thu16},
        schedule: ScheduleTimeline.constant(0x80),
        todayKey: thu16,
      );
      expect(result, StreakResult.zero);
    });

    test('bits above Sunday are ignored', () {
      final result = computeStreaks(
        completedDayKeys: {tue14, wed15, thu16},
        schedule: ScheduleTimeline.constant(0x80 | Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 3, longest: 3));
    });

    test('completions after today are not counted', () {
      final result = computeStreaks(
        completedDayKeys: {wed15, thu16, fri17},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 2, longest: 2));
    });

    test('keys that are not calendar dates are ignored', () {
      final result = computeStreaks(
        // 30 February and month 13 do not exist; 1 March 2026 does.
        completedDayKeys: {20260228, 20260230, 20261301, 20260301},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: 20260301,
      );
      expect(result, const StreakResult(current: 2, longest: 2));
    });

    test('a very old completion does not affect a recent streak', () {
      final result = computeStreaks(
        completedDayKeys: {10101, wed15, thu16},
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result, const StreakResult(current: 2, longest: 2));
    });

    test('decades of daily history count every day', () {
      // Built in UTC so the list is the same in every time zone.
      final completed = <int>{
        for (
          var day = DateTime.utc(2000);
          !day.isAfter(DateTime.utc(2026, 7, 16));
          day = DateTime.utc(day.year, day.month, day.day + 1)
        )
          dayKey(day),
      };
      final result = computeStreaks(
        completedDayKeys: completed,
        schedule: ScheduleTimeline.constant(Schedule.everyDay.mask),
        todayKey: thu16,
      );
      expect(result.current, completed.length);
      expect(result.longest, completed.length);
    });
  });

  group('computeStreaks matches a day-by-day walk', () {
    test('on random histories and schedules', () {
      final random = Random(20260716);
      for (var trial = 0; trial < 400; trial++) {
        final mask = 1 + random.nextInt(0x7F);
        final today = DateTime(
          2024 + random.nextInt(4),
          1,
          1 + random.nextInt(365),
        );
        final span = 1 + random.nextInt(200);
        final density = random.nextDouble();
        final completed = <int>{
          for (var back = -3; back < span; back++)
            if (random.nextDouble() < density)
              dayKey(DateTime(today.year, today.month, today.day - back)),
        };
        final todayKey = dayKey(today);
        expect(
          computeStreaks(
            completedDayKeys: completed,
            schedule: ScheduleTimeline.constant(mask),
            todayKey: todayKey,
          ),
          _walkEveryDay(completed, Schedule(mask), todayKey),
          reason: 'mask $mask, today $todayKey, completed $completed',
        );
      }
    });
  });
}

/// Reference implementation: steps one calendar day at a time over the
/// whole history, exactly as the rules in `computeStreaks` are worded.
/// Slow on long histories, which is why the app does not use it.
StreakResult _walkEveryDay(
  Set<int> completed,
  Schedule schedule,
  int todayKey,
) {
  if (schedule.weekdays.isEmpty || completed.isEmpty) {
    return StreakResult.zero;
  }
  var current = 0;
  var cursor = dateFromDayKey(todayKey);
  while (true) {
    final key = dayKey(cursor);
    if (schedule.isScheduled(cursor.weekday)) {
      if (completed.contains(key)) {
        current++;
      } else if (key != todayKey) {
        break;
      }
    }
    cursor = previousDay(cursor);
  }
  var longest = 0;
  var running = 0;
  final first = completed.reduce(min);
  for (final day in dateRange(
    dateFromDayKey(first),
    dateFromDayKey(todayKey),
  )) {
    if (!schedule.isScheduled(day.weekday)) continue;
    running = completed.contains(dayKey(day)) ? running + 1 : 0;
    longest = max(longest, running);
  }
  return StreakResult(current: current, longest: longest);
}
