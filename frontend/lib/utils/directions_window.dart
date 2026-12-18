/// Hours before an activity start that directions use the device.
/// A new user, and a user with no stored value, uses this.
const int defaultDirectionsPreVisitHours = 2;

/// Hours after an activity start that directions still use the device.
/// A new user, and a user with no stored value, uses this.
const int defaultDirectionsPostVisitHours = 6;

/// True when directions should start from the device.
///
/// [start] is the activity start, the same anchor as the pre-visit buffer.
/// The window is [start] minus [preHours] through [start] plus [postHours],
/// inclusive. No prior stop, or no start, still uses the device.
bool directionsUseDeviceLocation({
  required DateTime? start,
  required bool hasPriorStop,
  required int preHours,
  required int postHours,
  required DateTime now,
}) {
  if (!hasPriorStop) return true;
  if (start == null) return true;
  final pre = preHours < 0 ? 0 : preHours;
  final post = postHours < 0 ? 0 : postHours;
  final startUtc = start.toUtc();
  final nowUtc = now.toUtc();
  final windowStart = startUtc.subtract(Duration(hours: pre));
  final windowEnd = startUtc.add(Duration(hours: post));
  return !nowUtc.isBefore(windowStart) && !nowUtc.isAfter(windowEnd);
}

/// Plan hours win when they are present, including 0. Otherwise the viewer's
/// profile hours. A negative profile value is treated as 0.
/// Used for both hours before and hours after.
int effectiveDirectionsHours({
  required int? planHours,
  required int userHours,
}) {
  if (planHours != null && planHours >= 0) return planHours;
  if (userHours < 0) return 0;
  return userHours;
}

/// Same rule as [effectiveDirectionsHours].
int effectiveDirectionsPostVisitHours({
  required int? planHours,
  required int userHours,
}) {
  return effectiveDirectionsHours(planHours: planHours, userHours: userHours);
}

/// A non-negative whole number, or null when [value] is not one.
int? nonNegativeWholeHours(dynamic value) {
  if (value is int) return value < 0 ? null : value;
  if (value is num && value == value.roundToDouble()) {
    final hours = value.toInt();
    return hours < 0 ? null : hours;
  }
  return null;
}

/// Profile hours. Missing or unreadable values use [fallback]. A negative number is 0.
int userDirectionsHours(dynamic value, int fallback) {
  if (value == null) return fallback;
  if (value is num && value < 0) return 0;
  return nonNegativeWholeHours(value) ?? fallback;
}

/// Hours before. Missing or unreadable values are 2. A negative number is 0.
int userDirectionsPreVisitHours(dynamic value) {
  return userDirectionsHours(value, defaultDirectionsPreVisitHours);
}

/// Hours after. Missing or unreadable values are 6. A negative number is 0.
int userDirectionsPostVisitHours(dynamic value) {
  return userDirectionsHours(value, defaultDirectionsPostVisitHours);
}

/// Plan override. Missing, blank, negative, or unreadable means no override.
int? planDirectionsHours(dynamic value) {
  if (value == null) return null;
  return nonNegativeWholeHours(value);
}

int? planDirectionsPreVisitHours(dynamic value) => planDirectionsHours(value);

int? planDirectionsPostVisitHours(dynamic value) => planDirectionsHours(value);
