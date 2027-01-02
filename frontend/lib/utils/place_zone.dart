/// Queensland stays on AEST. Other places keep the zone they already resolved.
const queenslandZones = <String>{
  'Australia/Brisbane',
  'Australia/Queensland',
  'Australia/Lindeman',
};

bool isQueenslandAddress(String address) {
  final text = address.trim();
  if (text.isEmpty) return false;
  if (RegExp(r'\bQLD\b', caseSensitive: false).hasMatch(text)) return true;
  return RegExp(r'\bQueensland\b', caseSensitive: false).hasMatch(text) &&
      RegExp(r'\bAustralia\b', caseSensitive: false).hasMatch(text);
}

/// A Queensland place stores Australia/Brisbane unless it already has a
/// year-round Queensland zone. A blank non-Queensland zone stays blank.
String placeZoneForAddress(String zone, String address) {
  final next = zone.trim();
  if (!isQueenslandAddress(address)) return next;
  if (queenslandZones.contains(next)) return next;
  return 'Australia/Brisbane';
}
