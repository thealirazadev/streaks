import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/logger.dart';
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/daos/habit_dao.dart';
import 'package:streaks/data/database/daos/habit_entry_dao.dart';
import 'package:streaks/data/database/daos/habit_schedule_dao.dart';
import 'package:streaks/data/repositories/habit_repository.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';

final Schedule mondays = Schedule.fromWeekdays([DateTime.monday]);

void main() {
  late AppDatabase database;
  late HabitRepository repository;
  late HabitScheduleDao scheduleDao;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = HabitRepository(
      HabitDao(database),
      HabitEntryDao(database),
      const Logger('test'),
    );
    scheduleDao = HabitScheduleDao(database);
  });

  tearDown(() async {
    await database.close();
  });

  Future<int> createHabit(Schedule schedule) async {
    final result = await repository.createHabit(
      name: 'Read',
      color: 0xFFE4572E,
      schedule: schedule,
    );
    return result.when(ok: (id) => id, error: (failure) => throw failure);
  }

  Future<void> editSchedule(int id, Schedule schedule, int day) async {
    final result = await repository.updateHabit(
      id: id,
      name: 'Read',
      color: 0xFFE4572E,
      schedule: schedule,
      scheduleEffectiveFrom: day,
    );
    result.when(ok: (_) {}, error: (failure) => throw failure);
  }

  Future<List<ScheduleChange>> history(int id) =>
      repository.watchScheduleTimeline(id).first.then((t) => t.changes);

  test('a new habit starts with its schedule since the start', () async {
    final id = await createHabit(mondays);

    expect(await history(id), [
      ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: mondays.mask),
    ]);
  });

  test('a schedule edit applies from the given day onward', () async {
    final id = await createHabit(mondays);

    await editSchedule(id, Schedule.everyDay, 20260727);

    expect(await history(id), [
      ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: mondays.mask),
      ScheduleChange(effectiveFrom: 20260727, mask: Schedule.everyDay.mask),
    ]);
    final habit = (await HabitDao(database).watchActiveHabits().first).single;
    expect(habit.scheduleMask, Schedule.everyDay.mask);
  });

  test('an edit that keeps the schedule adds no history', () async {
    final id = await createHabit(mondays);

    await editSchedule(id, mondays, 20260727);

    expect(await history(id), hasLength(1));
  });

  test('the last edit of a day wins, and undoing it leaves no trace', () async {
    final id = await createHabit(mondays);

    await editSchedule(id, Schedule.everyDay, 20260727);
    await editSchedule(id, Schedule.none.toggle(DateTime.friday), 20260727);
    expect(await history(id), [
      ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: mondays.mask),
      ScheduleChange(effectiveFrom: 20260727, mask: 0x10),
    ]);

    await editSchedule(id, mondays, 20260727);
    expect(await history(id), [
      ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: mondays.mask),
    ]);
  });

  test('edits on later days stack up in order', () async {
    final id = await createHabit(mondays);

    await editSchedule(id, Schedule.everyDay, 20260720);
    await editSchedule(id, mondays, 20260727);

    expect(await history(id), [
      ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: mondays.mask),
      ScheduleChange(effectiveFrom: 20260720, mask: Schedule.everyDay.mask),
      ScheduleChange(effectiveFrom: 20260727, mask: mondays.mask),
    ]);
  });

  test('an edit dated before a later change replaces that change', () async {
    // For example after the device clock or time zone moved backward.
    final id = await createHabit(mondays);

    await editSchedule(id, Schedule.everyDay, 20260727);
    await editSchedule(id, Schedule.none.toggle(DateTime.friday), 20260720);

    expect(await history(id), [
      ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: mondays.mask),
      ScheduleChange(effectiveFrom: 20260720, mask: 0x10),
    ]);
  });

  test('a habit without history keeps its old schedule for the past', () async {
    // Habits restored by undo, or written by an older build, may have no
    // history rows. Their first edit must not rewrite the past either.
    final id = await HabitDao(database).insertHabit(
      HabitsCompanion.insert(
        name: 'Run',
        color: 0xFF3B7A57,
        scheduleMask: Value(mondays.mask),
        createdAt: DateTime.utc(2026, 7, 1),
      ),
    );
    expect(await history(id), isEmpty);

    await editSchedule(id, Schedule.everyDay, 20260727);

    expect(await history(id), [
      ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: mondays.mask),
      ScheduleChange(effectiveFrom: 20260727, mask: Schedule.everyDay.mask),
    ]);
  });

  test('deleting a habit deletes its schedule history', () async {
    final id = await createHabit(mondays);
    await editSchedule(id, Schedule.everyDay, 20260727);

    await repository.deleteHabit(id);

    final rows = await database.select(database.habitSchedules).get();
    expect(rows, isEmpty);
  });

  test('undoing a delete brings the schedule history back', () async {
    final id = await createHabit(mondays);
    await editSchedule(id, Schedule.everyDay, 20260727);
    final before = await history(id);

    final deleted = (await repository.deleteHabit(id)).when(
      ok: (deleted) => deleted,
      error: (failure) => throw failure,
    );
    expect(deleted.scheduleChanges, before);
    final restored = await repository.restoreHabit(deleted);

    expect(restored.isOk, isTrue);
    expect(await history(id), before);
  });

  test('currentScheduleMask is null for a missing habit', () async {
    expect(await scheduleDao.currentScheduleMask(999), isNull);
  });

  group('upgrade from schema 1', () {
    test('gives each existing habit its schedule since the start', () async {
      final upgraded = AppDatabase(
        NativeDatabase.memory(setup: (db) => db.execute(_versionOneDatabase)),
      );
      addTearDown(upgraded.close);

      final rows = await (upgraded.select(
        upgraded.habitSchedules,
      )..orderBy([(t) => OrderingTerm.asc(t.habitId)])).get();

      expect(
        [
          for (final row in rows)
            (row.habitId, row.effectiveFrom, row.scheduleMask),
        ],
        [(1, scheduleSinceStartKey, 0x01), (2, scheduleSinceStartKey, 0x7F)],
      );
      // Entries written before the upgrade are untouched.
      final entries = await upgraded.select(upgraded.habitEntries).get();
      expect(entries, hasLength(1));
    });
  });
}

/// The version 1 schema with two habits and one entry, the way a device
/// that installed the first release would have it.
const String _versionOneDatabase = '''
  CREATE TABLE habits (
    id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    color INTEGER NOT NULL,
    schedule_mask INTEGER NOT NULL DEFAULT 127,
    reminder_enabled INTEGER NOT NULL DEFAULT 0,
    reminder_minute_of_day INTEGER NULL,
    archived INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
  );
  CREATE TABLE habit_entries (
    id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
    habit_id INTEGER NOT NULL REFERENCES habits (id) ON DELETE CASCADE,
    date INTEGER NOT NULL,
    done INTEGER NOT NULL DEFAULT 1,
    UNIQUE (habit_id, date)
  );
  INSERT INTO habits (name, color, schedule_mask, created_at)
    VALUES ('Read', 1, 1, 1782950400), ('Run', 2, 127, 1782950400);
  INSERT INTO habit_entries (habit_id, date) VALUES (1, 20260706);
  PRAGMA user_version = 1;
''';
