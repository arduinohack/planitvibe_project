const { canonicalMembershipRole } = require('../middleware/roleCheck');
const { personDisplayName } = require('./mailCopy');

const ROLE_RANK = { Owner: 0, Collaborator: 1, Guest: 2 };

function eventRoleLabels(planType) {
  return typeof planType === 'string' && planType.trim().toLowerCase() === 'plan';
}

function distributionRoleLabel(planType, storedRole) {
  const eventLabels = eventRoleLabels(planType);
  const role = canonicalMembershipRole(storedRole);
  if (role === 'Owner') return eventLabels ? 'Host' : 'Organizer';
  if (role === 'Collaborator') return eventLabels ? 'Planner' : 'Co-Planner';
  if (role === 'Guest') return eventLabels ? 'Guest' : 'Attendee';
  return '';
}

function distributionFormat(query) {
  const source = query || {};
  if (!Object.prototype.hasOwnProperty.call(source, 'format')) return { format: 'plain' };
  const value = source.format;
  if (value == null || value === '') return { format: 'plain' };
  if (value === 'plain' || value === 'labeled') return { format: value };
  return { error: 'Format must be plain or labeled' };
}

function distributionGuests(query) {
  const source = query || {};
  if (!Object.prototype.hasOwnProperty.call(source, 'includeGuests')) {
    return { includeGuests: true };
  }
  const value = source.includeGuests;
  if (value == null || value === '' || value === 'true') return { includeGuests: true };
  if (value === 'false') return { includeGuests: false };
  return { error: 'includeGuests must be true or false' };
}

function buildDistributionList(people, planType, options) {
  const includeGuests = !options || options.includeGuests !== false;
  const rows = [];
  const seen = new Set();
  for (const person of people || []) {
    const email = person && typeof person.email === 'string' ? person.email.trim() : '';
    if (!email) continue;
    const key = email.toLowerCase();
    if (seen.has(key)) continue;
    const role = canonicalMembershipRole(person.role);
    const label = distributionRoleLabel(planType, role);
    if (!label) continue;
    if (!includeGuests && role === 'Guest') continue;
    seen.add(key);
    rows.push({
      email,
      name: personDisplayName(person, email),
      label,
      rank: ROLE_RANK[role],
    });
  }
  rows.sort((a, b) => {
    if (a.rank !== b.rank) return a.rank - b.rank;
    return a.email.toLowerCase().localeCompare(b.email.toLowerCase());
  });
  return {
    emails: rows.map((row) => row.email),
    labeled: rows.map((row) => `${row.name} (${row.label}) <${row.email}>`).join(', '),
  };
}

module.exports = {
  distributionRoleLabel,
  distributionFormat,
  distributionGuests,
  buildDistributionList,
};
