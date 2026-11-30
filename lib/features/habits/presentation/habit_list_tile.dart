import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:streaks/app/theme/app_spacing.dart';
import 'package:streaks/core/today.dart';
import 'package:streaks/data/repositories/habit_repository_provider.dart';
import 'package:streaks/features/habits/domain/habit.dart';
import 'package:streaks/features/streaks/application/streak_provider.dart';
import 'package:streaks/features/streaks/domain/streak.dart';
import 'package:streaks/features/streaks/presentation/streak_badge.dart';

/// A single row in the habit list: a color bar, the habit name, the
/// current/longest streak, and a toggle for today's completion.
class HabitListTile extends ConsumerWidget {
  const HabitListTile({required this.habit, this.onTap, super.key});

  final Habit habit;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todayKey = ref.watch(todayKeyProvider);
    final completedAsync = ref.watch(completedDayKeysProvider(habit.id));
    final streakAsync = ref.watch(streakProvider(habit));
    final isDoneToday = completedAsync.maybeWhen(
      data: (completed) => completed.contains(todayKey),
      orElse: () => false,
    );
    final streak = streakAsync.maybeWhen(
      data: (value) => value,
      orElse: () => StreakResult.zero,
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: IntrinsicHeight(
            child: Row(
              children: [
                Container(width: 4, color: Color(habit.color)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.space16,
                      vertical: AppSpacing.space12,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          habit.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.space4),
                        StreakBadge(streak: streak),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.space8,
                  ),
                  child: _CompletionToggle(
                    habit: habit,
                    dayKey: todayKey,
                    isDone: isDoneToday,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CompletionToggle extends ConsumerWidget {
  const _CompletionToggle({
    required this.habit,
    required this.dayKey,
    required this.isDone,
  });

  final Habit habit;

  /// The day this toggle shows and writes. Passing the key the tile was
  /// built with means a tap always changes the day the user is looking at.
  final int dayKey;
  final bool isDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Semantics(
      label: isDone
          ? 'Mark ${habit.name} not done'
          : 'Mark ${habit.name} done',
      button: true,
      child: SizedBox(
        width: 48,
        height: 48,
        child: IconButton(
          onPressed: () => _toggle(context, ref),
          icon: Icon(
            isDone ? Icons.check_circle : Icons.circle_outlined,
            color: isDone ? Color(habit.color) : theme.colorScheme.outline,
          ),
        ),
      ),
    );
  }

  Future<void> _toggle(BuildContext context, WidgetRef ref) async {
    // Captured before the await so no BuildContext is used across the async gap.
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(habitRepositoryProvider);
    final result = await repository.toggleDay(habit.id, dayKey);
    result.when(
      ok: (_) {},
      error: (failure) {
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
      },
    );
  }
}
