/// Maps each `schemaVersion` to the change it introduced. Update this
/// alongside `AppDatabase.schemaVersion` and its `MigrationStrategy`; never
/// edit a note (or the migration step it documents) once shipped.
const Map<int, String> schemaVersionNotes = {
  1: 'Initial schema: Habits and HabitEntries tables.',
  2:
      'HabitSchedules table: schedule history per habit, so editing a '
      'schedule no longer changes how past days are judged. Backfilled with '
      "each habit's current schedule, effective since the start.",
};
