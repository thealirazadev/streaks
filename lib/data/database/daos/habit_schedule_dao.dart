import 'package:drift/drift.dart';
import 'package:streaks/core/date_utils.dart' as date_utils;
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/tables/habit_schedules_table.dart';
import 'package:streaks/data/database/tables/habits_table.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';

part 'habit_schedule_dao.g.dart';

/// Queries and mutations for the `HabitSchedules` table, the history of
/// each habit's weekly schedule.
@DriftAccessor(tables: [Habits, HabitSchedules])
class HabitScheduleDao extends DatabaseAccessor<AppDatabase>
    with _$HabitScheduleDaoMixin {
  HabitScheduleDao(super.db);

  /// Streams [habitId]'s schedule changes, oldest first. Empty for a habit
  /// that has no recorded history.
  Stream<List<ScheduleChange>> watchScheduleChanges(int habitId) {
    final query = select(habitSchedules)
      ..where((t) => t.habitId.equals(habitId))
      ..orderBy([(t) => OrderingTerm.asc(t.effectiveFrom)]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          ScheduleChange(
            effectiveFrom: row.effectiveFrom,
            mask: row.scheduleMask,
          ),
      ],
    );
  }

  /// [habitId]'s schedule changes, oldest first, read once. Empty for a
  /// habit that has no recorded history.
  Future<List<ScheduleChange>> scheduleChanges(int habitId) async {
    final query = select(habitSchedules)
      ..where((t) => t.habitId.equals(habitId))
      ..orderBy([(t) => OrderingTerm.asc(t.effectiveFrom)]);
    final rows = await query.get();
    return [
      for (final row in rows)
        ScheduleChange(
          effectiveFrom: row.effectiveFrom,
          mask: row.scheduleMask,
        ),
    ];
  }

  /// Writes [changes] back as [habitId]'s schedule history. Used to restore
  /// a habit's history when undoing a delete; the caller guarantees the
  /// habit has no history rows yet.
  Future<void> insertScheduleChanges(
    int habitId,
    List<ScheduleChange> changes,
  ) {
    if (changes.isEmpty) {
      return Future.value();
    }
    return batch((batch) {
      batch.insertAll(habitSchedules, [
        for (final change in changes)
          HabitSchedulesCompanion.insert(
            habitId: habitId,
            effectiveFrom: change.effectiveFrom,
            scheduleMask: change.mask,
          ),
      ]);
    });
  }

  /// The schedule mask currently stored on habit [habitId], or null when
  /// there is no such habit.
  Future<int?> currentScheduleMask(int habitId) {
    final query = selectOnly(habits)
      ..addColumns([habits.scheduleMask])
      ..where(habits.id.equals(habitId));
    return query.map((row) => row.read(habits.scheduleMask)).getSingleOrNull();
  }

  /// Records [mask] as the schedule [habitId] has always had. Used when a
  /// habit is created.
  Future<void> insertInitialSchedule(int habitId, int mask) {
    return into(habitSchedules).insert(
      HabitSchedulesCompanion.insert(
        habitId: habitId,
        effectiveFrom: scheduleSinceStartKey,
        scheduleMask: mask,
      ),
    );
  }

  /// Records that [habitId]'s schedule changed from [previousMask] to
  /// [newMask] starting on the day [effectiveFrom] (a day key; today's
  /// local date when omitted).
  ///
  /// Days before [effectiveFrom] keep the schedule they had. A habit with
  /// no history yet (created before histories were kept, or restored
  /// without one) first gets [previousMask] as its schedule since the
  /// start. Any change recorded for a later day is dropped, since this edit
  /// is now the latest. A change back to the schedule already in force the
  /// day before removes the day's entry instead of adding a redundant one,
  /// so editing back and forth on one day leaves a single, clean history.
  Future<void> recordScheduleChange({
    required int habitId,
    required int previousMask,
    required int newMask,
    int? effectiveFrom,
  }) {
    final from = effectiveFrom ?? date_utils.todayKey();
    assert(
      from > scheduleSinceStartKey,
      'effectiveFrom must be a real day key',
    );
    return transaction(() async {
      final ofHabit = habitSchedules.habitId.equals(habitId);
      final existing = await (select(
        habitSchedules,
      )..where((t) => ofHabit)).get();
      if (existing.isEmpty) {
        await insertInitialSchedule(habitId, previousMask);
      }
      await (delete(
            habitSchedules,
          )..where((t) => ofHabit & t.effectiveFrom.isBiggerOrEqualValue(from)))
          .go();
      final before =
          await (select(habitSchedules)
                ..where((t) => ofHabit)
                ..orderBy([(t) => OrderingTerm.desc(t.effectiveFrom)])
                ..limit(1))
              .getSingleOrNull();
      if (before?.scheduleMask != newMask) {
        await into(habitSchedules).insert(
          HabitSchedulesCompanion.insert(
            habitId: habitId,
            effectiveFrom: from,
            scheduleMask: newMask,
          ),
        );
      }
    });
  }
}
