/// Clock as h:mm am/pm. [hour] is 0 through 23. Minutes are two digits.
String formatClock12(int hour, int minute) {
  final shownHour = hour % 12 == 0 ? 12 : hour % 12;
  final shownMinute = minute.toString().padLeft(2, '0');
  final suffix = hour >= 12 ? 'pm' : 'am';
  return '$shownHour:$shownMinute $suffix';
}

/// yyyy-MM-dd plus a 12-hour clock. The date and time fields are used as stored.
String formatDatedClock(DateTime value) {
  final year = value.year.toString().padLeft(4, '0');
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '$year-$month-$day ${formatClock12(value.hour, value.minute)}';
}

/// Parses [formatDatedClock]. An unreadable value is null.
DateTime? tryParseDatedClock(String text) {
  final match = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2}) (\d{1,2}):(\d{2}) ([ap]m)$',
  ).firstMatch(text.trim().toLowerCase());
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  var hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hour < 1 || hour > 12 || minute < 0 || minute > 59) return null;
  final pm = match.group(6) == 'pm';
  if (hour == 12) {
    hour = pm ? 12 : 0;
  } else if (pm) {
    hour += 12;
  }
  return DateTime(year, month, day, hour, minute);
}
