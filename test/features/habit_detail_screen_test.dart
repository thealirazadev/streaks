import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/date_utils.dart' as date_utils;
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/database_provider.dart';
import 'package:streaks/features/habits/presentation/habit_detail_screen.dart';
import 'package:streaks/features/habits/presentation/habit_list_screen.dart';
import 'package:streaks/features/streaks/presentation/heatmap_calendar.dart';

void main() {
  Future<Habit> insertHabit(AppDatabase db) async {
    final id = await db
        .into(db.habits)
        .insert(
          HabitsCompanion.insert(
            name: 'Read',
            color: 0xFFE4572E,
            createdAt: DateTime.now().toUtc(),
          ),
        );
    return (db.select(db.habits)..where((t) => t.id.equals(id))).getSingle();
  }

  AppDatabase openDatabase() {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    return database;
  }

  // Unmount so drift cancels its stream queries and their timers fire before the test ends.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  testWidgets('shows the empty history message and an empty heatmap', (
    tester,
  ) async {
    final database = openDatabase();
    final habit = await insertHabit(database);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: MaterialApp(home: HabitDetailScreen(habit: habit)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('No completions yet. Mark today done to begin.'),
      findsOneWidget,
    );
    expect(find.byType(HeatmapCalendar), findsOneWidget);
    expect(find.text('0'), findsNWidgets(2)); // current and best streak
    await unmount(tester);
  });

  testWidgets('tapping today\'s heatmap cell toggles completion', (
    tester,
  ) async {
    final database = openDatabase();
    final habit = await insertHabit(database);
    final todayKey = date_utils.todayKey();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: MaterialApp(home: HabitDetailScreen(habit: habit)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(ValueKey('heatmap-cell-$todayKey')));
    await tester.tap(find.byKey(ValueKey('heatmap-cell-$todayKey')));
    await tester.pumpAndSettle();

    expect(
      find.text('No completions yet. Mark today done to begin.'),
      findsNothing,
    );
    expect(
      find.text('1'),
      findsNWidgets(2),
    ); // current and best streak are now 1

    // Tapping again removes the entry (idempotent toggle).
    await tester.ensureVisible(find.byKey(ValueKey('heatmap-cell-$todayKey')));
    await tester.tap(find.byKey(ValueKey('heatmap-cell-$todayKey')));
    await tester.pumpAndSettle();

    expect(
      find.text('No completions yet. Mark today done to begin.'),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('shows edits saved to the habit after the screen opened', (
    tester,
  ) async {
    final database = openDatabase();
    final habit = await insertHabit(database);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: MaterialApp(home: HabitDetailScreen(habit: habit)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Read'), findsNWidgets(2)); // app bar and heading

    // What the edit form does on save: update the stored row.
    await (database.update(database.habits)
          ..where((t) => t.id.equals(habit.id)))
        .write(const HabitsCompanion(name: Value('Read daily')));
    await tester.pumpAndSettle();

    expect(find.text('Read'), findsNothing);
    expect(find.text('Read daily'), findsNWidgets(2));
    await unmount(tester);
  });

  testWidgets('Undo after a delete puts the habit and its history back', (
    tester,
  ) async {
    final database = openDatabase();
    final habit = await insertHabit(database);
    final todayKey = date_utils.todayKey();
    await database
        .into(database.habitEntries)
        .insert(
          HabitEntriesCompanion.insert(habitId: habit.id, date: todayKey),
        );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: HabitListScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    // Back on the list, with the habit gone.
    expect(find.byType(HabitDetailScreen), findsNothing);
    expect(find.text('No habits yet'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    final habits = await database.select(database.habits).get();
    expect(habits.single, habit); // same id, createdAt and settings
    final entries = await database.select(database.habitEntries).get();
    expect(entries.map((e) => e.date), [todayKey]);
    expect(find.text('Read'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await unmount(tester);
  });
}
