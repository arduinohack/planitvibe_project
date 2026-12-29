/// Display duration from stored minutes.
///
/// 24 hours or less stays hours:minutes, with unpadded hours and two-digit
/// minutes. Longer than 24 hours uses days, hours, and minutes. Zero hour
/// and minute parts are omitted. Storage stays minutes.
String formatActivityDuration(int minutes) {
  final negative = minutes < 0;
  final total = minutes.abs();
  final sign = negative ? '-' : '';
  if (total <= 24 * 60) {
    final hours = total ~/ 60;
    final mins = (total % 60).toString().padLeft(2, '0');
    return '$sign$hours:$mins';
  }
  final days = total ~/ (24 * 60);
  final hours = (total % (24 * 60)) ~/ 60;
  final mins = total % 60;
  final parts = <String>['${days}D'];
  if (hours > 0) parts.add('${hours}h');
  if (mins > 0) parts.add('${mins}m');
  return '$sign${parts.join(' ')}';
}
