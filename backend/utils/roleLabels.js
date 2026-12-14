const { canonicalMembershipRole } = require('../middleware/roleCheck');

// Stored roles stay Owner, Collaborator, and Guest. These are the only display words.
const ROLE_LABELS = {
  trip: {
    Owner: 'Organizer',
    Collaborator: 'Co-Planner',
    Guest: 'Attendee',
  },
  event: {
    Owner: 'Host',
    Collaborator: 'Planner',
    Guest: 'Guest',
  },
};

function usesEventRoleLabels(planType) {
  const type = typeof planType === 'string' ? planType.trim().toLowerCase() : '';
  return type === 'plan' || type === 'event';
}

// Unknown and empty roles return '' so mail and the distribution list skip them.
// A missing plan type uses the trip column. Pending invites use that path.
function roleLabel(storedRole, planType) {
  const role = canonicalMembershipRole(storedRole);
  if (!role) return '';
  const table = usesEventRoleLabels(planType) ? ROLE_LABELS.event : ROLE_LABELS.trip;
  return table[role] || '';
}

module.exports = {
  ROLE_LABELS,
  usesEventRoleLabels,
  roleLabel,
};
