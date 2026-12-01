import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:streaks/core/today.dart';
import 'package:streaks/data/repositories/habit_repository_provider.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/habits/domain/schedule_history.dart';
import 'package:streaks/features/streaks/domain/streak.dart';
import 'package:streaks/features/streaks/domain/streak_calculator.dart';

/// Streams the completed day keys for a single habit, keyed by habit id.
final completedDayKeysProvider = StreamProvider.family<Set<int>, int>((
  ref,
  habitId,
) {
  final repository = ref.watch(habitRepositoryProvider);
  return repository.watchCompletedDayKeys(habitId);
});

/// Streams the history of a single habit's weekly schedule, keyed by habit
/// id. Empty when the habit has no recorded history.
final scheduleTimelineProvider = StreamProvider.family<ScheduleTimeline, int>((
  ref,
  habitId,
) {
  final repository = ref.watch(habitRepositoryProvider);
  return repository.watchScheduleTimeline(habitId);
});

/// Derives the current and longest streak for [habit] from its completed
/// day keys and its schedule history, so each past day is judged by the
/// schedule in force on that day. A habit with no recorded history falls
/// back to its current schedule for every day. Today comes from
/// [todayKeyProvider], so the streak is recomputed when the date changes,
/// not only when the entries do; the pure `computeStreaks` function itself
/// never reads the clock.
final streakProvider = Provider.family<AsyncValue<StreakResult>, Habit>((
  ref,
  habit,
) {
  final completedAsync = ref.watch(completedDayKeysProvider(habit.id));
  final timelineAsync = ref.watch(scheduleTimelineProvider(habit.id));
  final todayKey = ref.watch(todayKeyProvider);
  return switch (timelineAsync) {
    AsyncData(value: final timeline) => completedAsync.whenData(
      (completed) => computeStreaks(
        completedDayKeys: completed,
        schedule: timeline.isEmpty
            ? ScheduleTimeline.constant(habit.scheduleMask)
            : timeline,
        todayKey: todayKey,
      ),
    ),
    AsyncError(:final error, :final stackTrace) => AsyncError<StreakResult>(
      error,
      stackTrace,
    ),
    _ => const AsyncLoading<StreakResult>(),
  };
});
