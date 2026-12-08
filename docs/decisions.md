# Design decisions

## 1. Drift over SQLite for storage

The data is relational and range-queried: habits with many dated completion rows, queried per
habit and per month, with a schema that will change. Drift gives a typed schema, reactive
`watch()` streams that feed Riverpod providers directly, and versioned migrations
(`schemaVersion` plus `schema_versions.dart` as the change log). A key-value store such as Hive
would have pushed the relational modeling, range queries, and migrations into hand-written code.
Everything stays in one private database file on the device, with no account and no network.

## 2. Days are integer keys, not timestamps

A completion is keyed by an integer `yyyymmdd` built from the local calendar date
(`dayKey` in `core/date_utils.dart`). Equality and range queries on an integer are simple, a
completion cannot drift to a neighbouring day because of the time it was recorded, and the key
means the same thing to the user regardless of when in the day they tapped. `createdAt` on a
habit is the one real timestamp and is stored in UTC.

## 3. Completion is the presence of a row

A day is done when a `HabitEntries` row exists for (`habitId`, `date`); there is no "not done"
row. A unique key on that pair makes a duplicate impossible, and `HabitEntryDao.toggle` checks
for the row and inserts or deletes it inside one transaction, so two quick taps cannot race
between the check and the write, and toggling twice always returns to the starting state. The
`done` column (default `true`) is kept so an explicit not-done marker can be added later without
a migration.

## 4. The streak calculator is a pure function

`computeStreaks` takes the completed day keys, the habit's schedule history (a
`ScheduleTimeline`), and an injected `todayKey`, and never reads the clock, so rollover and
schedule behavior are unit tested without device time.
The rules:

- Only scheduled weekdays count; an unscheduled day neither breaks nor extends a streak.
- Each day is judged by the schedule in force on that day, so editing a schedule never rewrites
  streaks already earned or misses already recorded.
- The current streak walks back from today. An incomplete scheduled today does not break the
  streak, because the day is not over; it is simply not counted. An incomplete scheduled day
  before today ends the walk.
- The longest streak is the longest run of consecutive scheduled, completed days from the first
  completion through today.
- An empty schedule always yields zero, and so does a mask with no Monday to Sunday bit set.
- Completions after today, and keys that are not a real calendar date, are ignored.

The calculator turns each key into an integer day number once (through UTC, which has no
daylight-saving changes) and works on the sorted completions: two completions are in the same run
exactly when no scheduled day falls between them. Its cost follows the number of completions, not
the number of calendar days they span, so a habit with years of history, or one stray old key,
does not make every list rebuild step through each day back to its first completion.

## 5. Weekly schedule as a seven-bit mask

`scheduleMask` stores the scheduled weekdays in one integer, bit 0 for Monday through bit 6 for
Sunday, defaulting to `0x7F` (every day). It fits in a single column, needs no join table, and
the calculator checks a weekday with one bit test.

## 6. Foreign keys are switched on for every connection

`HabitEntries.habitId` references `Habits` with `ON DELETE CASCADE`, but SQLite ignores foreign
keys unless each connection enables them. Without that, deleting a habit left its entries
behind. `AppDatabase` now runs `PRAGMA foreign_keys = ON` in `beforeOpen`, and a DAO test covers
the cascade.

## 7. Delete with undo, archive without loss

Archiving only hides a habit from the active list; its entries are kept and it can be restored
from the archived screen. Deleting asks for confirmation, then cascades to the entries.
`HabitRepository.deleteHabit` reads the stored habit row and its completed day keys in the same
transaction as the delete and returns them as a `DeletedHabit`, so the snapshot is exactly what
was removed rather than the screen's possibly stale copy. The SnackBar's Undo hands that snapshot
to `HabitRepository.restoreHabit`, which reinserts the row unchanged (same id and `createdAt`, so
the habit returns to its old place in the list) and batch-inserts the day keys with
`HabitEntryDao.insertEntries`, all in one transaction: a failed history write rolls the habit
back too, and the failure is shown in a SnackBar. Because the id is reused, pressing Undo twice
cannot create a duplicate habit.

## 8. Writes return a `Result`, and every failure is shown

Repository writes catch database exceptions, log them with the shared `Logger`, and return a
`Result` carrying a `DbFailure` with a short user-facing message such as "Could not save. Please
try again." Raw exception text never reaches the UI. Callers show the message in a SnackBar. The
habit list's completion toggle originally discarded a failed result; it now shows the same
SnackBar as the detail screen.

## 9. Validation is pure and enforced twice

`validateHabitName` trims the input, rejects an empty or whitespace-only name, and caps it at 80
characters, returning a sealed `HabitNameValid` or `HabitNameInvalid`. It has no Flutter
dependency, so it is tested on its own, and the form controller uses it for inline errors.

Characters are counted as the user sees them (grapheme clusters, through `package:characters`),
which is also how the name field's counter counts. Dart's `String.length` counts UTF-16 code
units instead, so an emoji counted as two or more, and a name the counter showed as well under 80
was rejected as too long. The `Habits.name` column check counts code units too, so it carries a
larger cap of 400 (`habitNameMaxCodeUnits`, five per character) as a second line of defense, and
the validator applies the same cap so a name it accepts is never refused on insert.

## 10. Hand-written providers, generated database code

Providers are plain `Provider`, `StreamProvider`, and `NotifierProvider` declarations rather than
`@riverpod` code generation, which keeps the provider layer readable with no generated files to
follow; `riverpod_annotation` and `riverpod_generator` stay pinned in case generation is adopted
later. Drift's `.g.dart` files are generated, not committed: CI runs
`dart run build_runner build --delete-conflicting-outputs` before analysis and tests, and the same
command is needed locally after `flutter pub get`. Widgets go through providers and the
repository, never a DAO.

## 11. A heatmap that stays cheap to scroll

`HeatmapCalendar` builds one section per month, most recent first, rather than one list item per
day, so a year of history stays cheap to build and scroll. A done day uses the habit color, a
scheduled day that was missed uses a neutral surface, and an unscheduled day uses a low-opacity
outline, so the states differ by more than color alone. Whether a day was scheduled comes from
the schedule in force on that day (the same `ScheduleTimeline` the streaks use), so a schedule edit
does not repaint earlier days. Today always gets a ring, and future days render as blank space and
cannot be tapped.

Each month is a grid of Monday-first week rows with seven equal columns under weekday initials.
It used to be a `Wrap` of 16dp cells, which fitted about sixteen cells per row on a phone, so the
leading blanks meant nothing and a weekday landed in a different column every week. The visible
square stays about 16dp, but each day's whole slot (one seventh of the width, 48dp tall) is the
tap target and the semantics node. Seven 48dp columns need 336dp, so on a 360dp-wide phone with
the detail screen's 16dp padding a column is about 47dp wide; from 368dp up it meets the 48dp
minimum in both directions.

## 12. Tests use an in-memory database

DAO and widget tests open `AppDatabase(NativeDatabase.memory())`, so they exercise real SQL with
no device. Widget tests pump an empty widget to unmount the screen before closing the database,
which lets Drift's stream timers drain instead of failing the test with pending timers.
