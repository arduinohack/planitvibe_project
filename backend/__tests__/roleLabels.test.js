const fs = require('fs');
const path = require('path');
const { ROLE_LABELS, roleLabel } = require('../utils/roleLabels');

function browserTable(file, name) {
  const text = fs.readFileSync(file, 'utf8');
  const match = text.match(new RegExp(`const ${name} = \\{ Owner: '([^']+)', Collaborator: '([^']+)', Guest: '([^']+)' \\}`));
  expect(match).not.toBeNull();
  return { Owner: match[1], Collaborator: match[2], Guest: match[3] };
}

describe('role labels', () => {
  test('trip and event columns are the only display words', () => {
    expect(roleLabel('Owner', 'trip')).toBe('Organizer');
    expect(roleLabel('Collaborator', 'trip')).toBe('Co-Planner');
    expect(roleLabel('Guest', 'trip')).toBe('Attendee');
    expect(roleLabel('Owner', 'plan')).toBe('Host');
    expect(roleLabel('Collaborator', 'event')).toBe('Planner');
    expect(roleLabel('Guest', ' EVENT ')).toBe('Guest');
    expect(roleLabel('Guest', '')).toBe('Attendee');
    expect(roleLabel('Guest', null)).toBe('Attendee');
    expect(roleLabel('Wanderer', 'plan')).toBe('Guest');
    expect(roleLabel('planner', 'trip')).toBe('Co-Planner');
    expect(roleLabel('nope', 'trip')).toBe('');
  });

  test('admin and import pages use the same six words', () => {
    const root = path.join(__dirname, '..', '..');
    for (const file of ['admin-web/app.js', 'impExp-web/app.js']) {
      const full = path.join(root, file);
      expect(browserTable(full, 'trip')).toEqual(ROLE_LABELS.trip);
      expect(browserTable(full, 'event')).toEqual(ROLE_LABELS.event);
    }
  });
});
