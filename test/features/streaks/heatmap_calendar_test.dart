import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/date_utils.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';
import 'package:streaks/features/streaks/presentation/heatmap_calendar.dart';

// July 2026 starts on a Wednesday; "today" is Thursday 30 July.
const int today = 20260730;

Future<void> pumpHeatmap(
  WidgetTester tester, {
  double width = 360,
  ValueChanged<int>? onDayTap,
  Set<int> completed = const {},
  ScheduleTimeline? scheduleHistory,
}) async {
  tester.view.physicalSize = Size(width, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: HeatmapCalendar(
            completedDayKeys: completed,
            scheduleMask: Schedule.everyDay.mask,
            habitColor: Colors.teal,
            todayKey: today,
            scheduleHistory: scheduleHistory,
            monthsBack: 2,
            onDayTap: onDayTap,
          ),
        ),
      ),
    ),
  );
}

Finder cell(int key) => find.byKey(ValueKey('heatmap-cell-$key'));

void main() {
  for (final width in [360.0, 600.0]) {
    testWidgets('days of a weekday share a column at width $width', (
      tester,
    ) async {
      await pumpHeatmap(tester, width: width);
      // Every Monday of July 2026, and the 1st (a Wednesday) against the
      // other Wednesdays.
      for (final days in [
        [6, 13, 20, 27],
        [1, 8, 15, 22, 29],
      ]) {
        final xs = {
          for (final day in days) tester.getCenter(cell(20260700 + day)).dx,
        };
        expect(xs, hasLength(1), reason: 'July $days are not aligned');
      }
      final monday = tester.getCenter(cell(20260706)).dx;
      final sunday = tester.getCenter(cell(20260712)).dx;
      expect(sunday, greaterThan(monday));
      // A week is one row: Monday 6 and Sunday 12 share a row.
      expect(
        tester.getCenter(cell(20260712)).dy,
        tester.getCenter(cell(20260706)).dy,
      );
    });
  }

  testWidgets('day slots meet the 48dp tap target guideline', (tester) async {
    // 368dp leaves 336dp, seven 48dp columns, inside the 16dp padding.
    final handle = tester.ensureSemantics();
    await pumpHeatmap(tester, width: 368, onDayTap: (_) {});
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('on a narrow screen the columns share the width evenly', (
    tester,
  ) async {
    await pumpHeatmap(tester, width: 360, onDayTap: (_) {});
    final slot = tester.getSize(cell(20260715));
    expect(slot.width, closeTo(328 / 7, 0.01));
    expect(slot.height, 48);
  });

  testWidgets('tapping anywhere in a day slot reports that day', (
    tester,
  ) async {
    final tapped = <int>[];
    await pumpHeatmap(tester, onDayTap: tapped.add);
    final slot = tester.getRect(cell(20260715));
    await tester.tapAt(slot.topLeft + const Offset(2, 2));
    await tester.tapAt(slot.bottomRight - const Offset(2, 2));
    expect(tapped, [20260715, 20260715]);
    expect(slot.height, greaterThanOrEqualTo(48));
  });

  testWidgets('future days are blank and cannot be tapped', (tester) async {
    final tapped = <int>[];
    await pumpHeatmap(tester, onDayTap: tapped.add);
    expect(cell(20260731), findsNothing);
    expect(cell(today), findsOneWidget);
    expect(dayKey(DateTime(2026, 7, 31)), greaterThan(today));
  });

  testWidgets('each day is shown with the schedule in force that day', (
    tester,
  ) async {
    // Mondays only until Monday 20 July, every day from then on.
    await pumpHeatmap(
      tester,
      scheduleHistory: ScheduleTimeline([
        ScheduleChange(
          effectiveFrom: scheduleSinceStartKey,
          mask: Schedule.fromWeekdays([DateTime.monday]).mask,
        ),
        ScheduleChange(effectiveFrom: 20260720, mask: Schedule.everyDay.mask),
      ]),
    );
    Color? fillOf(int key) {
      final square = tester.widget<Container>(
        find.descendant(of: cell(key), matching: find.byType(Container)),
      );
      return (square.decoration! as BoxDecoration).color;
    }

    final scheduledMonday = fillOf(20260713);
    final tuesdayBefore = fillOf(20260714);
    final tuesdayAfter = fillOf(20260721);
    expect(tuesdayAfter, scheduledMonday);
    expect(tuesdayBefore, isNot(scheduledMonday));
  });
}
