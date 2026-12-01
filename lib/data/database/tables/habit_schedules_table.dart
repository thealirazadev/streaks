import 'package:drift/drift.dart';
import 'package:streaks/data/database/tables/habits_table.dart';

/// The history of a habit's weekly schedule. Each row says which weekdays
/// were scheduled from [effectiveFrom] until the next row's day, so past
/// days keep being judged by the schedule that applied to them after the
/// habit is edited. `Habits.scheduleMask` always equals the mask of the
/// latest row.
class HabitSchedules extends Table {
  IntColumn get id => integer().autoIncrement()();

  IntColumn get habitId =>
      integer().references(Habits, #id, onDelete: KeyAction.cascade)();

  /// Day key (`yyyymmdd`) of the first day this schedule applies to, or
  /// `0` for a habit's first schedule, which applies to all earlier days.
  IntColumn get effectiveFrom => integer()();

  /// Bitmask of scheduled weekdays: bit 0 = Monday .. bit 6 = Sunday.
  IntColumn get scheduleMask => integer()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {habitId, effectiveFrom},
  ];
}
