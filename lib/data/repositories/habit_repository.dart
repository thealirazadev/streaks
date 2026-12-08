import 'package:drift/drift.dart';
import 'package:streaks/core/failures.dart';
import 'package:streaks/core/logger.dart';
import 'package:streaks/core/result.dart';
import 'package:streaks/data/database/app_database.dart';
import 'package:streaks/data/database/daos/habit_dao.dart';
import 'package:streaks/data/database/daos/habit_entry_dao.dart';
import 'package:streaks/data/database/daos/habit_schedule_dao.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';

/// Facade over the habit DAOs, returning domain models and streams.
///
/// Write operations return a [Result] so callers handle failure explicitly;
/// read streams are exposed directly and surface failures through Riverpod's
/// `AsyncValue.error` at the provider layer.
class HabitRepository {
  HabitRepository(this._habitDao, this._habitEntryDao, this._logger)
    : _scheduleDao = HabitScheduleDao(_habitDao.attachedDatabase);

  final HabitDao _habitDao;
  final HabitEntryDao _habitEntryDao;
  final HabitScheduleDao _scheduleDao;
  final Logger _logger;

  /// Streams the history of [habitId]'s weekly schedule. Empty for a habit
  /// with no recorded history; callers then fall back to its current
  /// schedule.
  Stream<ScheduleTimeline> watchScheduleTimeline(int habitId) =>
      _scheduleDao.watchScheduleChanges(habitId).map(ScheduleTimeline.new);

  /// Streams non-archived habits, oldest first.
  Stream<List<Habit>> watchActiveHabits() => _habitDao.watchActiveHabits();

  /// Streams archived habits, oldest first.
  Stream<List<Habit>> watchArchivedHabits() => _habitDao.watchArchivedHabits();

  /// Streams the set of completed day keys for [habitId].
  Stream<Set<int>> watchCompletedDayKeys(int habitId) =>
      _habitEntryDao.watchCompletedDayKeys(habitId);

  /// Toggles completion for [habitId] on the given day [key]. Callers pass
  /// the day they are showing (for "today", the value of `todayKeyProvider`)
  /// so the write lands on the day the user tapped.
  Future<Result<void>> toggleDay(int habitId, int key) async {
    try {
      await _habitEntryDao.toggle(habitId, key);
      return const Result.ok(null);
    } catch (error, stackTrace) {
      _logger.error('Failed to toggle habit entry', error, stackTrace);
      return Result.error(
        DbFailure('Could not save. Please try again.', cause: error),
      );
    }
  }

  /// Creates a habit with the given [name], [color], and [schedule].
  Future<Result<int>> createHabit({
    required String name,
    required int color,
    required Schedule schedule,
  }) async {
    try {
      final id = await _habitDao.transaction(() async {
        final id = await _habitDao.insertHabit(
          HabitsCompanion.insert(
            name: name.trim(),
            color: color,
            scheduleMask: Value(schedule.mask),
            createdAt: DateTime.now().toUtc(),
          ),
        );
        await _scheduleDao.insertInitialSchedule(id, schedule.mask);
        return id;
      });
      return Result.ok(id);
    } catch (error, stackTrace) {
      _logger.error('Failed to create habit', error, stackTrace);
      return Result.error(
        DbFailure('Could not save. Please try again.', cause: error),
      );
    }
  }

  /// Updates an existing habit's name, color, and schedule.
  ///
  /// A changed schedule applies from [scheduleEffectiveFrom] (a day key,
  /// today when omitted) onward. Earlier days keep the schedule they had,
  /// so the edit does not rewrite past streaks.
  Future<Result<void>> updateHabit({
    required int id,
    required String name,
    required int color,
    required Schedule schedule,
    int? scheduleEffectiveFrom,
  }) async {
    try {
      await _habitDao.transaction(() async {
        final previousMask = await _scheduleDao.currentScheduleMask(id);
        await _habitDao.updateHabit(
          id: id,
          name: name.trim(),
          color: color,
          scheduleMask: schedule.mask,
        );
        if (previousMask != null && previousMask != schedule.mask) {
          await _scheduleDao.recordScheduleChange(
            habitId: id,
            previousMask: previousMask,
            newMask: schedule.mask,
            effectiveFrom: scheduleEffectiveFrom,
          );
        }
      });
      return const Result.ok(null);
    } catch (error, stackTrace) {
      _logger.error('Failed to update habit', error, stackTrace);
      return Result.error(
        DbFailure('Could not save. Please try again.', cause: error),
      );
    }
  }

  /// Archives or unarchives the habit with [id]. Archiving hides it from
  /// the active list; its entries are never touched.
  Future<Result<void>> setArchived(int id, bool archived) async {
    try {
      await _habitDao.setArchived(id, archived);
      return const Result.ok(null);
    } catch (error, stackTrace) {
      _logger.error('Failed to set archived flag', error, stackTrace);
      return Result.error(
        DbFailure('Could not save. Please try again.', cause: error),
      );
    }
  }

  /// Permanently deletes the habit with [id], its entries and its schedule
  /// history (cascade).
  ///
  /// The habit row, its completed day keys and its schedule history are
  /// read in the same transaction as the delete and returned, so
  /// [restoreHabit] can undo exactly what was removed, even if the caller's
  /// copy of the habit was stale or a day was toggled just before the
  /// delete.
  Future<Result<DeletedHabit>> deleteHabit(int id) async {
    try {
      final deleted = await _habitDao.transaction(() async {
        final habit = await _habitDao.findHabit(id);
        if (habit == null) {
          return null;
        }
        final completed = await _habitEntryDao.completedDayKeys(id);
        final schedules = await _scheduleDao.scheduleChanges(id);
        await _habitDao.deleteHabit(id);
        return DeletedHabit(
          habit: habit,
          completedDayKeys: completed,
          scheduleChanges: schedules,
        );
      });
      if (deleted == null) {
        return const Result.error(DbFailure('This habit was already deleted.'));
      }
      return Result.ok(deleted);
    } catch (error, stackTrace) {
      _logger.error('Failed to delete habit', error, stackTrace);
      return Result.error(
        DbFailure('Could not delete. Please try again.', cause: error),
      );
    }
  }

  /// Puts back a habit removed by [deleteHabit], for an "Undo" action.
  ///
  /// The habit keeps its original id and creation time, so it returns to
  /// the same place in the list, and past days are judged by the schedules
  /// they had before the delete. The habit and its history are written in
  /// one transaction: either both come back or neither does, never a habit
  /// with its history missing. Restoring the same habit twice fails instead
  /// of creating a duplicate.
  Future<Result<void>> restoreHabit(DeletedHabit deleted) async {
    try {
      await _habitDao.transaction(() async {
        await _habitDao.reinsertHabit(deleted.habit);
        await _habitEntryDao.insertEntries(
          deleted.habit.id,
          deleted.completedDayKeys,
        );
        await _scheduleDao.insertScheduleChanges(
          deleted.habit.id,
          deleted.scheduleChanges,
        );
      });
      return const Result.ok(null);
    } catch (error, stackTrace) {
      _logger.error('Failed to restore habit', error, stackTrace);
      return Result.error(
        DbFailure('Could not restore. Please try again.', cause: error),
      );
    }
  }
}
