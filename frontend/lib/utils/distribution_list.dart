import '../models/plan_role_label.dart';

/// Owner and Collaborator can copy the list. Guests cannot.
bool mayCopyDistributionList(String? storedRole) {
  return storedRole == 'Owner' || storedRole == 'Collaborator';
}

/// Switch title. The guest word comes from [planRoleLabel].
String includeAudienceTitle(String? planType) {
  final label = planRoleLabel(planType, 'Guest').toLowerCase();
  final plural = label.endsWith('s') ? label : '${label}s';
  return 'Include $plural';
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
