/// Page title, then a name the user typed, then the address itself.
String activityLinkLabel({
  required String linkTitle,
  required String linkName,
  required String linkUrl,
}) {
  final fetched = linkTitle.trim();
  if (fetched.isNotEmpty) return fetched;
  final typed = linkName.trim();
  if (typed.isNotEmpty) return typed;
  return linkUrl.trim();
}

/// Writes [airlineName] into Service Provider only while that field is blank.
String serviceProviderForAirline({
  required String current,
  required String airlineName,
}) {
  if (current.trim().isNotEmpty) return current;
  return airlineName.trim();
}
