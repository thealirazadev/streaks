import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:streaks/core/date_utils.dart';

/// Returns the current local wall-clock time.
typedef Clock = DateTime Function();

/// The clock the app reads "now" from. Tests override it to move time
/// forward without waiting for the real date to change.
final clockProvider = Provider<Clock>((ref) => DateTime.now);

/// Today's local day key (`yyyymmdd`), kept current while the app runs.
///
/// Everything that shows or writes "today" watches this provider instead of
/// reading the clock during a build, so a screen left open across midnight
/// moves to the new day on its own. The value changes in two ways:
///
/// - a timer fires just after the next local midnight, and
/// - [TodayKeyNotifier.refresh] is called when the app returns to the
///   foreground (see `StreaksApp`), because a suspended app's timers do not
///   run, so the midnight timer alone can fire late or not at all.
final todayKeyProvider = NotifierProvider<TodayKeyNotifier, int>(
  TodayKeyNotifier.new,
);

class TodayKeyNotifier extends Notifier<int> {
  Timer? _rollover;

  @override
  int build() {
    ref.onDispose(_cancelRollover);
    final now = ref.watch(clockProvider)();
    _scheduleRollover(now);
    return dayKey(now);
  }

  /// Re-reads the clock and updates the day key if the date has changed.
  /// Cheap and safe to call at any time; listeners are only notified when
  /// the day actually changes.
  void refresh() {
    final now = ref.read(clockProvider)();
    _scheduleRollover(now);
    final key = dayKey(now);
    if (key != state) {
      state = key;
    }
  }

  void _scheduleRollover(DateTime now) {
    _cancelRollover();
    // Both ends are local wall-clock times, so the difference is the real
    // time left in today, including a 23 or 25 hour daylight-saving day.
    final midnight = nextDay(DateTime(now.year, now.month, now.day));
    // A timer that fires a moment early would read the old date; [refresh]
    // then reschedules for the few milliseconds left, so this self-corrects.
    _rollover = Timer(midnight.difference(now), refresh);
  }

  void _cancelRollover() {
    _rollover?.cancel();
    _rollover = null;
  }
}
