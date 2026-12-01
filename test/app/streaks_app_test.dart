import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:streaks/app/streaks_app.dart';
import 'package:streaks/core/today.dart';
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/database_provider.dart';
import 'package:streaks/features/habits/presentation/habit_list_screen.dart';

void main() {
  testWidgets('re-reads the date when the app returns to the foreground', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    var now = DateTime(2026, 7, 16, 22);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          clockProvider.overrideWithValue(() => now),
        ],
        child: const StreaksApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HabitListScreen)),
    );
    expect(container.read(todayKeyProvider), 20260716);

    // Backgrounded overnight: a suspended app's timers do not run, so only
    // the resume can notice that the date changed.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = DateTime(2026, 7, 17, 7, 30);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(container.read(todayKeyProvider), 20260717);

    // Unmount so drift and the rollover timer are cleaned up before the end.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}
