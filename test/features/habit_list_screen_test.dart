import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/core/today.dart';
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/database_provider.dart';
import 'package:streaks/features/habits/presentation/habit_list_screen.dart';

void main() {
  // Unmount so drift cancels its stream queries and their timers fire before the test ends.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  testWidgets('shows the empty state with no habits', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: HabitListScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No habits yet'), findsOneWidget);
    expect(find.text('Add habit'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('shows a previously created habit', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await database
        .into(database.habits)
        .insert(
          HabitsCompanion.insert(
            name: 'Read',
            color: 0xFFE4572E,
            createdAt: DateTime.now().toUtc(),
          ),
        );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
        child: const MaterialApp(home: HabitListScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Read'), findsOneWidget);
    expect(find.text('No habits yet'), findsNothing);
    await unmount(tester);
  });

  testWidgets('moves to the new day at midnight while left open', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final habitId = await database
        .into(database.habits)
        .insert(
          HabitsCompanion.insert(
            name: 'Read',
            color: 0xFFE4572E,
            createdAt: DateTime.utc(2026, 7, 1),
          ),
        );
    await database
        .into(database.habitEntries)
        .insert(HabitEntriesCompanion.insert(habitId: habitId, date: 20260716));
    var now = DateTime(2026, 7, 16, 23, 59);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          clockProvider.overrideWithValue(() => now),
        ],
        child: const MaterialApp(home: HabitListScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    now = DateTime(2026, 7, 17, 0, 0, 1);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();

    // Thursday was done; Friday has not been yet.
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);

    // A tap now marks Friday, the day on screen, not Thursday.
    await tester.tap(find.byIcon(Icons.circle_outlined));
    await tester.pumpAndSettle();
    final days = await (database.select(
      database.habitEntries,
    )).map((row) => row.date).get();
    expect(days, unorderedEquals([20260716, 20260717]));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await unmount(tester);
  });
}
