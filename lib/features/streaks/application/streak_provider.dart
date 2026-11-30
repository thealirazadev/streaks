import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:streaks/core/today.dart';
import 'package:streaks/data/repositories/habit_repository_provider.dart';
import 'package:streaks/features/habits/domain/habit.dart';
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

/// Derives the current and longest streak for [habit] from its completed
/// day keys. Today comes from [todayKeyProvider], so the streak is
/// recomputed when the date changes, not only when the entries do; the
/// pure `computeStreaks` function itself never reads the clock.
final streakProvider = Provider.family<AsyncValue<StreakResult>, Habit>((
  ref,
  habit,
) {
  final completedAsync = ref.watch(completedDayKeysProvider(habit.id));
  final todayKey = ref.watch(todayKeyProvider);
  return completedAsync.whenData(
    (completed) => computeStreaks(
      completedDayKeys: completed,
      scheduleMask: habit.scheduleMask,
      todayKey: todayKey,
    ),
  );
});
