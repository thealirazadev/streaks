import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:streaks/data/database/tables/habit_entries_table.dart';
import 'package:streaks/data/database/tables/habit_schedules_table.dart';
import 'package:streaks/data/database/tables/habits_table.dart';

part 'app_database.g.dart';

/// The app's local SQLite database. A single instance is opened for the
/// lifetime of the app (see `data/database/database_provider.dart`); tests
/// construct their own instance over `NativeDatabase.memory()`.
@DriftDatabase(tables: [Habits, HabitEntries, HabitSchedules])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        await m.createTable(habitSchedules);
        // The past schedules of existing habits were never stored, so their
        // current schedule becomes the one they have always had. That keeps
        // every existing streak exactly as it was; only later edits start
        // a new period.
        await customStatement(
          'INSERT INTO habit_schedules (habit_id, effective_from, schedule_mask) '
          'SELECT id, 0, schedule_mask FROM habits',
        );
      }
    },
    // SQLite ignores foreign keys unless enabled per connection; without this,
    // deleting a habit would leave its entries behind instead of cascading.
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

QueryExecutor _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'streaks.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
