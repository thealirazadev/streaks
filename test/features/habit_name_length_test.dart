import 'package:drift/drift.dart' show InvalidDataException;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/constants.dart';
import 'package:streaks/core/logger.dart';
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/daos/habit_dao.dart';
import 'package:streaks/data/database/daos/habit_entry_dao.dart';
import 'package:streaks/data/database/database_provider.dart';
import 'package:streaks/data/repositories/habit_repository.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/domain/habit_validation.dart';
import 'package:streaks/features/habits/presentation/habit_form_screen.dart';

// Each of these is one character on screen but several UTF-16 code units:
// a surrogate pair, a skin-tone sequence, a flag, and a ZWJ family.
const String fire = '\u{1F525}'; // 2 code units
const String wave = '\u{1F44B}\u{1F3FD}'; // 4 code units
const String flag = '\u{1F1F5}\u{1F1F0}'; // 4 code units
const String family =
    '\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}'; // 11

void main() {
  group('validateHabitName counts characters as the user sees them', () {
    test('accepts 80 emoji', () {
      final result = validateHabitName(fire * 80);
      expect(result, isA<HabitNameValid>());
    });

    test('accepts 80 mixed characters with multi-unit emoji', () {
      final name = 'Run ${wave * 3}${flag * 3}$family${'a' * 69}';
      expect(name.length, greaterThan(80));
      expect(validateHabitName(name), isA<HabitNameValid>());
    });

    test('rejects 81 emoji', () {
      final result = validateHabitName(fire * 81);
      expect(result, isA<HabitNameInvalid>());
      expect(
        (result as HabitNameInvalid).message,
        'Name is too long (max 80 characters).',
      );
    });

    test('rejects a name too large to store even if it is short', () {
      // 40 characters on screen, 440 code units.
      expect(validateHabitName(family * 40), isA<HabitNameInvalid>());
    });

    test('an emoji-only name is not empty', () {
      expect(validateHabitName('  $fire  '), isA<HabitNameValid>());
    });
  });

  group('the Habits.name column', () {
    late AppDatabase database;

    setUp(() => database = AppDatabase(NativeDatabase.memory()));
    tearDown(() => database.close());

    Future<void> insert(String name) => HabitDao(database).insertHabit(
      HabitsCompanion.insert(
        name: name,
        color: 0xFFE4572E,
        createdAt: DateTime.utc(2026),
      ),
    );

    test('accepts exactly habitNameMaxCodeUnits code units', () async {
      await insert('a' * habitNameMaxCodeUnits);
      expect(await database.select(database.habits).get(), hasLength(1));
    });

    test('rejects one code unit more', () async {
      await expectLater(
        insert('a' * (habitNameMaxCodeUnits + 1)),
        throwsA(isA<InvalidDataException>()),
      );
    });
  });

  group('storing a name with emoji', () {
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

    tearDown(() => database.close());

    test('a name that passes validation can be created and updated', () async {
      final name = (validateHabitName(fire * 80) as HabitNameValid).trimmed;
      final created = await repository.createHabit(
        name: name,
        color: 0xFFE4572E,
        schedule: Schedule.everyDay,
      );
      final id = created.when(ok: (id) => id, error: (f) => fail(f.message));

      final longest =
          (validateHabitName('$family${wave * 79}') as HabitNameValid).trimmed;
      final updated = await repository.updateHabit(
        id: id,
        name: longest,
        color: 0xFFE4572E,
        schedule: Schedule.everyDay,
      );
      updated.when(ok: (_) {}, error: (f) => fail(f.message));

      final stored = await database.select(database.habits).getSingle();
      expect(stored.name, longest);
    });
  });

  testWidgets('the form saves a name the counter shows as within the limit', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: HabitFormScreen()),
      ),
    );
    // 56 characters on screen, 106 UTF-16 code units.
    final name = 'Daily ${fire * 50}';
    await tester.enterText(find.byType(TextField), name);
    await tester.pump();

    expect(find.text('${name.characters.length}/80'), findsOneWidget);
    expect(find.text('Name is too long (max 80 characters).'), findsNothing);
    final save = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(save.onPressed, isNotNull);

    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    final stored = await database.select(database.habits).getSingle();
    expect(stored.name, name);

    await tester.pumpWidget(const SizedBox());
    await database.close();
  });
}
