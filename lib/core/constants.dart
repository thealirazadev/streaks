/// App-wide constants shared across features.
library;

/// Minimum accepted length for a trimmed habit name.
const int habitNameMinLength = 1;

/// Maximum accepted length for a trimmed habit name, in user-perceived
/// characters (grapheme clusters), which is also what the name field's
/// counter shows.
const int habitNameMaxLength = 80;

/// Storage cap for a habit name in UTF-16 code units, the unit Dart's
/// `String.length` and the `Habits.name` column check count. One
/// character can take several code units (an emoji with a skin tone takes
/// four), so this allows five per character; it only stops names made of
/// unusually long sequences.
const int habitNameMaxCodeUnits = habitNameMaxLength * 5;

/// Schedule bitmask value meaning every weekday is scheduled.
const int everyDayScheduleMask = 0x7F;

/// Number of weekdays in a schedule bitmask.
const int daysPerWeek = 7;
