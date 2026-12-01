import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/database_provider.dart';
import 'package:streaks/features/habits/application/habit_form_controller.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/presentation/habit_form_screen.dart';

const List<int> _allWeekdays = [
  DateTime.monday,
  DateTime.tuesday,
  DateTime.wednesday,
  DateTime.thursday,
  DateTime.friday,
  DateTime.saturday,
  DateTime.sunday,
];

void main() {
  group('HabitFormController', () {
    late AppDatabase database;
    late ProviderContainer container;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      // Keep the auto-dispose controller alive for the whole test.
      container.listen(habitFormControllerProvider, (_, _) {});
    });

    tearDown(() async {
      container.dispose();
      await database.close();
    });

    HabitFormController controller() =>
        container.read(habitFormControllerProvider.notifier);
    HabitFormState state() => container.read(habitFormControllerProvider);

    test('cannot submit once every day is deselected', () async {
      controller().nameChanged('Read');
      for (final weekday in _allWeekdays) {
        controller().weekdayToggled(weekday);
      }

      expect(state().schedule, Schedule.none);
      expect(state().scheduleError, 'Pick at least one day.');
      expect(state().canSubmit, isFalse);
      expect(await controller().submit(), isFalse);
      expect(await database.select(database.habits).get(), isEmpty);
    });

    test('saves again once a day is picked', () async {
      controller().nameChanged('Read');
      for (final weekday in _allWeekdays) {
        controller().weekdayToggled(weekday);
      }
      controller().weekdayToggled(DateTime.saturday);

      expect(state().scheduleError, isNull);
      expect(state().canSubmit, isTrue);
      expect(await controller().submit(), isTrue);
      final habit = (await database.select(database.habits).get()).single;
      expect(
        habit.scheduleMask,
        Schedule.fromWeekdays([DateTime.saturday]).mask,
      );
    });

    test('an existing habit with no days must get one before saving', () async {
      final id = await database
          .into(database.habits)
          .insert(
            HabitsCompanion.insert(
              name: 'Old',
              color: defaultHabitColor,
              scheduleMask: const Value(0),
              createdAt: DateTime.utc(2026, 7, 1),
            ),
          );
      final habit = (await database.select(database.habits).get()).single;

      controller().startEditing(habit);
      expect(state().canSubmit, isFalse);
      expect(state().scheduleError, isNotNull);

      controller().weekdayToggled(DateTime.monday);
      expect(await controller().submit(), isTrue);
      final saved = await (database.select(
        database.habits,
      )..where((t) => t.id.equals(id))).getSingle();
      expect(saved.scheduleMask, Schedule.fromWeekdays([DateTime.monday]).mask);
    });
  });

  testWidgets('the form explains and blocks an empty schedule', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: HabitFormScreen()),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Read');
    await tester.pump();

    FilledButton save() => tester.widget(find.byType(FilledButton));
    expect(save().onPressed, isNotNull);
    expect(find.text('Pick at least one day.'), findsNothing);

    for (final label in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) {
      await tester.tap(find.text(label));
      await tester.pump();
    }

    expect(find.text('Pick at least one day.'), findsOneWidget);
    expect(save().onPressed, isNull);

    await tester.tap(find.text('Wed'));
    await tester.pump();

    expect(find.text('Pick at least one day.'), findsNothing);
    expect(save().onPressed, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}
