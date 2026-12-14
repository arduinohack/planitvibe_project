/// "12" or "24". Anything else uses [fallback].
String normalizeTimeFormat(String? value, {String fallback = '24'}) {
  final text = (value ?? '').trim();
  if (text == '12' || text == '24') return text;
  return fallback == '12' ? '12' : '24';
}

/// Clock only. "12" is `h:mm a` lowercase (`3:45 pm`). "24" is `HH:mm` (`15:45`).
String formatClock(int hour, int minute, [String timeFormat = '24']) {
  final minutes = minute.toString().padLeft(2, '0');
  if (normalizeTimeFormat(timeFormat) == '12') {
    final suffix = hour >= 12 ? 'pm' : 'am';
    final shown = hour % 12 == 0 ? 12 : hour % 12;
    return '$shown:$minutes $suffix';
  }
  return '${hour.toString().padLeft(2, '0')}:$minutes';
}
