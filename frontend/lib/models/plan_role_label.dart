/// Display labels for stored Owner, Collaborator, and Guest.
/// `plan` and `event` use the event column. Any other type, including none, uses the trip column.
const Map<String, String> _tripRoleLabels = {
  'Owner': 'Organizer',
  'Collaborator': 'Co-Planner',
  'Guest': 'Attendee',
};

const Map<String, String> _eventRoleLabels = {
  'Owner': 'Host',
  'Collaborator': 'Planner',
  'Guest': 'Guest',
};

String? _canonicalStoredRole(String storedRole) {
  switch (storedRole.trim().toLowerCase()) {
    case 'owner':
    case 'vibecoordinator':
    case 'coordinator':
      return 'Owner';
    case 'collaborator':
    case 'vibeplanner':
    case 'planner':
      return 'Collaborator';
    case 'guest':
    case 'wanderer':
      return 'Guest';
    default:
      return null;
  }
}

bool _usesEventRoleLabels(String? planType) {
  final type = (planType ?? '').trim().toLowerCase();
  return type == 'plan' || type == 'event';
}

/// Label for a stored membership role. A missing plan type uses the trip labels.
/// An empty role is Unknown. An unrecognized role is shown as stored.
String roleLabel(String storedRole, String? planType) {
  final role = _canonicalStoredRole(storedRole);
  if (role == null) {
    final raw = storedRole.trim();
    return raw.isEmpty ? 'Unknown' : raw;
  }
  final table = _usesEventRoleLabels(planType) ? _eventRoleLabels : _tripRoleLabels;
  return table[role] ?? storedRole;
}

/// Screen helper. Argument order is plan type, then stored role.
String planRoleLabel(String? planType, String storedRole) {
  return roleLabel(storedRole, planType);
}

/// Role line on the plan people list. Pending keeps the type label and adds Pending.
String planMemberRoleLine(String? planType, String storedRole, String status) {
  final label = planRoleLabel(planType, storedRole);
  if (status.trim().toLowerCase() == 'pending') {
    return '$label Pending';
  }
  return label;
}

/// Stored roles an Owner or Collaborator may send. Guest gets none.
/// The POST body uses these names. The form shows [planRoleLabel].
List<String> inviteStoredRoles(String? storedRole) {
  final role = storedRole?.trim();
  if (role == 'Owner') return const ['Collaborator', 'Guest'];
  if (role == 'Collaborator') return const ['Guest'];
  return const [];
}

/// Owner may assign an accepted Collaborator. Pending and Guest are not assignable.
bool canAssignAsOwner(
  String? callerStoredRole,
  String targetStoredRole,
  String status,
) {
  if (callerStoredRole?.trim() != 'Owner') return false;
  if (status.trim().toLowerCase() != 'accepted') return false;
  switch (targetStoredRole.trim().toLowerCase()) {
    case 'collaborator':
    case 'vibeplanner':
      return true;
    default:
      return false;
  }
}

/// Owner may resend a pending Collaborator or Guest. Collaborator may resend
/// a pending Guest. An accepted person has no resend action.
bool canResendInvite(
  String? callerStoredRole,
  String targetStoredRole,
  String status,
) {
  if (status.trim().toLowerCase() != 'pending') return false;
  return canRemoveStoredRole(callerStoredRole, targetStoredRole);
}

/// Owner may remove Collaborator or Guest. Collaborator may remove Guest.
/// Guest may remove none. Owner is never removable.
bool canRemoveStoredRole(String? callerStoredRole, String targetStoredRole) {
  switch (targetStoredRole.trim().toLowerCase()) {
    case 'collaborator':
    case 'vibeplanner':
      return inviteStoredRoles(callerStoredRole).contains('Collaborator');
    case 'guest':
    case 'wanderer':
      return inviteStoredRoles(callerStoredRole).contains('Guest');
    default:
      return false;
  }
}
