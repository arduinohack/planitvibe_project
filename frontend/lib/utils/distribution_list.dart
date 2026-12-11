/// Owner and Collaborator can copy the list. Guests cannot.
bool mayCopyDistributionList(String? storedRole) {
  return storedRole == 'Owner' || storedRole == 'Collaborator';
}

/// Switch title. Trip plans say attendees. Stored type plan says guests.
String includeAudienceTitle(String? planType) {
  final event = planType != null && planType.trim().toLowerCase() == 'plan';
  return event ? 'Include guests' : 'Include attendees';
}

/// The clipboard string for a distribution list. [format] is plain or labeled.
String distributionPasteText({
  required List<String> emails,
  required String labeled,
  required String format,
}) {
  if (format == 'labeled') return labeled;
  return emails.join(', ');
}

/// Confirmation after the list is copied. [count] is the number of addresses.
String copiedAddressesMessage(int count) {
  final noun = count == 1 ? 'address' : 'addresses';
  return 'Copied $count $noun';
}
