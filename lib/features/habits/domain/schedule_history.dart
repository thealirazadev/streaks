/// Day key used for a habit's first schedule. It is not a real date: it
/// marks a schedule that has applied since the beginning of the habit's
/// history, including any day completed before the habit was created.
const int scheduleSinceStartKey = 0;

/// One schedule in a habit's history: [mask] (bit 0 = Monday .. bit 6 =
/// Sunday) applies from the day [effectiveFrom] (a `yyyymmdd` day key, or
/// [scheduleSinceStartKey]) until the day before the next change.
class ScheduleChange {
  const ScheduleChange({required this.effectiveFrom, required this.mask});

  final int effectiveFrom;
  final int mask;

  @override
  bool operator ==(Object other) =>
      other is ScheduleChange &&
      other.effectiveFrom == effectiveFrom &&
      other.mask == mask;

  @override
  int get hashCode => Object.hash(effectiveFrom, mask);

  @override
  String toString() =>
      'ScheduleChange(effectiveFrom: $effectiveFrom, mask: $mask)';
}

/// The schedules a habit has had over time, so a past day is judged by
/// the schedule that was in force on that day rather than by today's.
///
/// The earliest change also covers every day before its [ScheduleChange.
/// effectiveFrom], so a history always has an answer for any day. When two
/// changes share a day, the later one in [changes] wins.
class ScheduleTimeline {
  ScheduleTimeline(Iterable<ScheduleChange> changes)
    : changes = List.unmodifiable(
        _dedupe(changes.toList()..sort(_byEffectiveFrom)),
      );

  /// A habit whose schedule has never changed: [mask] applies to every day.
  ScheduleTimeline.constant(int mask)
    : this([ScheduleChange(effectiveFrom: scheduleSinceStartKey, mask: mask)]);

  /// The changes in ascending [ScheduleChange.effectiveFrom] order, at
  /// most one per day.
  final List<ScheduleChange> changes;

  bool get isEmpty => changes.isEmpty;

  /// The weekday mask in force on the day [dayKey] (a `yyyymmdd` key): that
  /// of the latest change that took effect on or before it, or of the
  /// earliest change for a day before all of them. Zero for an empty
  /// timeline.
  int maskOn(int dayKey) {
    if (changes.isEmpty) {
      return 0;
    }
    var mask = changes.first.mask;
    for (final change in changes) {
      if (change.effectiveFrom > dayKey) {
        break;
      }
      mask = change.mask;
    }
    return mask;
  }

  static int _byEffectiveFrom(ScheduleChange a, ScheduleChange b) =>
      a.effectiveFrom.compareTo(b.effectiveFrom);

  // The sort is stable, so for a shared day the last change given is kept.
  static List<ScheduleChange> _dedupe(List<ScheduleChange> sorted) {
    final result = <ScheduleChange>[];
    for (final change in sorted) {
      if (result.isNotEmpty &&
          result.last.effectiveFrom == change.effectiveFrom) {
        result[result.length - 1] = change;
      } else {
        result.add(change);
      }
    }
    return result;
  }

  @override
  bool operator ==(Object other) {
    if (other is! ScheduleTimeline || other.changes.length != changes.length) {
      return false;
    }
    for (var i = 0; i < changes.length; i++) {
      if (other.changes[i] != changes[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(changes);

  @override
  String toString() => 'ScheduleTimeline($changes)';
}
