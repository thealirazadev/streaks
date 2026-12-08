import 'package:flutter/material.dart';
import 'package:streaks/app/theme/app_spacing.dart';
import 'package:streaks/core/constants.dart';
import 'package:streaks/core/date_utils.dart' as date_utils;
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';

/// Calendar heatmap of a habit's completion history, one cell per day,
/// grouped by month with the most recent month first. Each month is laid
/// out as Monday-first week rows of seven equal columns under weekday
/// initials, so a weekday always sits in the same column.
///
/// Each day is judged by the schedule in force on that day when
/// [scheduleHistory] is given, the same way streaks are, so a schedule edit
/// does not repaint the days before it. Without a history (or with an empty
/// one) every day is judged by [scheduleMask].
///
/// Fill follows `docs/design.md`: a not-scheduled or no-data day uses a
/// low-opacity outline, a scheduled-but-not-done day uses a neutral
/// surface, and a done day uses the habit color. Today's cell always gets
/// a ring. Tapping a cell invokes [onDayTap] when set (the detail screen
/// uses it to toggle completion); the whole slot around the 16dp square is
/// the tap target, at least 48dp tall and one seventh of the width wide.
/// Future days are rendered as blank space and are never tappable.
///
/// Only [monthsBack] month sections are built (not one item per day), so
/// scrolling a year of history stays cheap.
class HeatmapCalendar extends StatelessWidget {
  const HeatmapCalendar({
    required this.completedDayKeys,
    required this.scheduleMask,
    required this.habitColor,
    required this.todayKey,
    this.scheduleHistory,
    this.monthsBack = 12,
    this.onDayTap,
    super.key,
  });

  final Set<int> completedDayKeys;
  final int scheduleMask;
  final ScheduleTimeline? scheduleHistory;
  final Color habitColor;
  final int todayKey;
  final int monthsBack;
  final ValueChanged<int>? onDayTap;

  @override
  Widget build(BuildContext context) {
    final today = date_utils.dateFromDayKey(todayKey);
    final history = scheduleHistory;
    final schedule = history == null || history.isEmpty
        ? ScheduleTimeline.constant(scheduleMask)
        : history;

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: monthsBack,
      itemBuilder: (context, index) {
        final monthDate = DateTime(today.year, today.month - index);
        return _MonthGrid(
          monthDate: monthDate,
          todayKey: todayKey,
          completedDayKeys: completedDayKeys,
          schedule: schedule,
          habitColor: habitColor,
          onDayTap: onDayTap,
        );
      },
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.monthDate,
    required this.todayKey,
    required this.completedDayKeys,
    required this.schedule,
    required this.habitColor,
    required this.onDayTap,
  });

  final DateTime monthDate;
  final int todayKey;
  final Set<int> completedDayKeys;
  final ScheduleTimeline schedule;
  final Color habitColor;
  final ValueChanged<int>? onDayTap;

  static const List<String> _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  /// Column headers, Monday first.
  static const String _weekdayInitials = 'MTWTFSS';

  /// Visual size of a day square, per `docs/design.md`.
  static const double _cellSize = 16;

  @override
  Widget build(BuildContext context) {
    final firstOfMonth = DateTime(monthDate.year, monthDate.month);
    final daysInMonth = DateTime(monthDate.year, monthDate.month + 1, 0).day;
    // Leading blanks so day 1 lands under its correct weekday column
    // (Monday-first week, matching the schedule bitmask convention).
    final leadingBlanks = firstOfMonth.weekday - DateTime.monday;
    final weekCount =
        (leadingBlanks + daysInMonth + daysPerWeek - 1) ~/ daysPerWeek;
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_monthNames[firstOfMonth.month - 1]} ${firstOfMonth.year}',
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: AppSpacing.space8),
          // Each week is one row of seven equal columns, so a weekday keeps
          // its column at any screen width. Each day's slot is the full
          // column width and at least 48dp tall, and the whole slot is the
          // tap target, while the visible square stays small.
          LayoutBuilder(
            builder: (context, constraints) {
              final slotWidth = constraints.hasBoundedWidth
                  ? constraints.maxWidth / daysPerWeek
                  : kMinInteractiveDimension;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Row(
                      children: [
                        for (final initial in _weekdayInitials.split(''))
                          SizedBox(
                            width: slotWidth,
                            child: Text(
                              initial,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.outline,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (var week = 0; week < weekCount; week++)
                    Row(
                      children: [
                        for (var column = 0; column < daysPerWeek; column++)
                          _slot(
                            context,
                            day:
                                week * daysPerWeek + column - leadingBlanks + 1,
                            daysInMonth: daysInMonth,
                            width: slotWidth,
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _slot(
    BuildContext context, {
    required int day,
    required int daysInMonth,
    required double width,
  }) {
    const height = kMinInteractiveDimension;
    if (day < 1 || day > daysInMonth) {
      return SizedBox(width: width, height: height);
    }
    final date = DateTime(monthDate.year, monthDate.month, day);
    final key = date_utils.dayKey(date);
    if (key > todayKey) {
      // Future day: reserve the grid slot but render nothing.
      return SizedBox(width: width, height: height);
    }

    final theme = Theme.of(context);
    final isToday = key == todayKey;
    final isScheduled = Schedule(
      schedule.maskOn(key),
    ).isScheduled(date.weekday);
    final isDone = completedDayKeys.contains(key);

    final Color fill;
    if (isDone) {
      fill = habitColor;
    } else if (isScheduled) {
      fill = theme.colorScheme.surfaceContainerHighest;
    } else {
      fill = theme.colorScheme.outlineVariant.withValues(alpha: 0.4);
    }

    final status = isDone
        ? 'done'
        : (isScheduled ? 'not done' : 'not scheduled');
    final label =
        '${_monthNames[date.month - 1]} ${date.day}, ${date.year}: $status';

    return Semantics(
      label: label,
      button: onDayTap != null,
      child: GestureDetector(
        key: ValueKey('heatmap-cell-$key'),
        behavior: HitTestBehavior.opaque,
        onTap: onDayTap == null ? null : () => onDayTap!(key),
        child: SizedBox(
          width: width,
          height: height,
          child: Center(
            child: Container(
              width: _cellSize,
              height: _cellSize,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(3),
                border: isToday
                    ? Border.all(color: theme.colorScheme.primary, width: 1.5)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
