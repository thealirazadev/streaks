import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/logger.dart';
import 'package:streaks/core/result.dart';
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/daos/habit_dao.dart';
import 'package:streaks/data/database/daos/habit_entry_dao.dart';
import 'package:streaks/data/repositories/habit_repository.dart';
import 'package:streaks/features/habits/domain/habit.dart';

/// Fails the history write of a restore, after the habit row went in.
class _FailingEntryDao extends HabitEntryDao {
  _FailingEntryDao(super.db);

  @override
  Future<void> insertEntries(int habitId, Set<int> dayKeys) =>
      Future.error(StateError('disk full'));
}

void main() {
  late AppDatabase database;
  late HabitRepository repository;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = HabitRepository(
      HabitDao(database),
      HabitEntryDao(database),
      const Logger('test'),
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<int> createHabit(String name, DateTime createdAt) {
    return database
        .into(database.habits)
        .insert(
          HabitsCompanion.insert(
            name: name,
            color: 0xFFE4572E,
            scheduleMask: const Value(0x15),
            createdAt: createdAt,
          ),
        );
  }

  Future<void> complete(int habitId, Set<int> days) async {
    for (final day in days) {
      await database
          .into(database.habitEntries)
          .insert(HabitEntriesCompanion.insert(habitId: habitId, date: day));
    }
  }

  Future<List<Habit>> activeHabits() =>
      HabitDao(database).watchActiveHabits().first;

  Future<Set<int>> daysOf(int habitId) =>
      HabitEntryDao(database).completedDayKeys(habitId);

  DeletedHabit deletedOrFail(Result<DeletedHabit> result) => result.when(
    ok: (deleted) => deleted,
    error: (failure) => fail('delete failed: ${failure.message}'),
  );

  test('deleteHabit returns the stored habit and its history', () async {
    final id = await createHabit('Read', DateTime.utc(2026, 7, 1));
    await complete(id, {20260714, 20260716});

    final deleted = deletedOrFail(await repository.deleteHabit(id));

    expect(deleted.habit.id, id);
    expect(deleted.habit.name, 'Read');
    expect(deleted.habit.scheduleMask, 0x15);
    expect(deleted.completedDayKeys, {20260714, 20260716});
    expect(await activeHabits(), isEmpty);
    expect(await database.select(database.habitEntries).get(), isEmpty);
  });

  test('deleteHabit reports a habit that no longer exists', () async {
    final result = await repository.deleteHabit(404);

    expect(result.isError, isTrue);
  });

  test(
    'restoreHabit brings the habit back unchanged, in its old place',
    () async {
      final first = await createHabit('Read', DateTime.utc(2026, 7, 1));
      final middle = await createHabit('Run', DateTime.utc(2026, 7, 2));
      final last = await createHabit('Write', DateTime.utc(2026, 7, 3));
      await complete(middle, {20260713, 20260715});
      final before = await activeHabits();

      final deleted = deletedOrFail(await repository.deleteHabit(middle));
      final restored = await repository.restoreHabit(deleted);

      expect(restored.isOk, isTrue);
      final after = await activeHabits();
      expect(after.map((h) => h.id), [first, middle, last]);
      expect(after[1], before[1]); // every column, createdAt included
      expect(await daysOf(middle), {20260713, 20260715});
    },
  );

  test('restoring the same habit twice does not duplicate it', () async {
    final id = await createHabit('Read', DateTime.utc(2026, 7, 1));
    await complete(id, {20260716});
    final deleted = deletedOrFail(await repository.deleteHabit(id));

    expect((await repository.restoreHabit(deleted)).isOk, isTrue);
    expect((await repository.restoreHabit(deleted)).isError, isTrue);

    expect(await activeHabits(), hasLength(1));
    expect(await daysOf(id), {20260716});
  });

  test('a failed history write leaves no half-restored habit', () async {
    final id = await createHabit('Read', DateTime.utc(2026, 7, 1));
    await complete(id, {20260716});
    final deleted = deletedOrFail(await repository.deleteHabit(id));
    final failing = HabitRepository(
      HabitDao(database),
      _FailingEntryDao(database),
      const Logger('test'),
    );

    final result = await failing.restoreHabit(deleted);

    expect(result.isError, isTrue);
    expect(await activeHabits(), isEmpty);
    // The rolled-back restore did not burn the id: a retry still works.
    expect((await repository.restoreHabit(deleted)).isOk, isTrue);
    expect(await daysOf(id), {20260716});
  });
}
