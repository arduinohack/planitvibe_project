const SHARED_FIELDS = [
  'name',
  'startTime',
  'endTime',
  'location',
  'googlePlaceId',
  'details',
  'cost',
  'costType',
  'serviceProvider',
  'bookingReference',
  'urlLinks',
  'planId',
  'ownerId',
  'eventNum',
  'roomName',
  'extras',
  'timeZone',
  'startTimeZone',
  'endTimeZone',
];

// Known stored types. drive, public_transport, and walking_or_cycling are shared fields only.
// boating also keeps one origin, one destination, and their time zones.
const ACTIVITY_TYPES = [
  'flight',
  'train_ferry',
  'drive',
  'boating',
  'car_service',
  'dining',
  'lodging',
  'tour',
  'attraction',
  'cruise',
  'ceremony',
  'reception',
  'shuttle',
  'custom',
  'public_transport',
  'walking_or_cycling',
];

// Field → activity types that keep it. Schema default is '' only for customType.
// drive, public_transport, and walking_or_cycling are omitted: shared fields only.
const FIELD_TYPES = {
  originTimeZone: ['flight', 'train_ferry', 'boating'],
  destinationTimeZone: ['flight', 'train_ferry', 'boating'],
  gate: ['flight'],
  baggageClaim: ['flight'],
  roomNumber: ['lodging', 'ceremony', 'reception'],
  customType: ['custom'],
  origin: ['shuttle', 'train_ferry', 'cruise', 'boating'],
  originCountry: ['shuttle'],
  destination: ['shuttle', 'train_ferry', 'cruise', 'boating'],
  confirmation: ['shuttle', 'flight', 'train_ferry', 'cruise', 'lodging'],
};

const CLEARED_VALUE = {
  customType: '',
};

function normalizeType(type) {
  return typeof type === 'string' ? type.trim().toLowerCase() : '';
}

// Retired stored values. drive is Drive. train_ferry is Train/Ferry. lodging is Hotel/Lodging.
function activityTypeWriteError(type) {
  const normalized = normalizeType(type);
  if (normalized === 'car') return 'Activity type car is no longer valid';
  if (normalized === 'train') return 'Activity type train is no longer valid';
  if (normalized === 'hotel') return 'Activity type hotel is no longer valid';
  return null;
}

function hasOwn(source, field) {
  return !!source && Object.prototype.hasOwnProperty.call(source, field);
}

function plainActivity(activity) {
  if (activity && typeof activity.toObject === 'function') return activity.toObject();
  return activity || {};
}

function clearedValue(field) {
  return hasOwn(CLEARED_VALUE, field) ? CLEARED_VALUE[field] : undefined;
}

function specificFieldsFor(type) {
  const normalized = normalizeType(type);
  return Object.keys(FIELD_TYPES).filter((field) => FIELD_TYPES[field].includes(normalized));
}

function applyTypeChange(existingActivity, newType, body) {
  const existing = plainActivity(existingActivity);
  const incoming = body && typeof body === 'object' ? body : {};
  const nextType = newType !== undefined && newType !== null && newType !== ''
    ? newType
    : (hasOwn(incoming, 'type') ? incoming.type : existing.type);
  const typeChanged = normalizeType(nextType) !== normalizeType(existing.type);
  const owned = new Set(specificFieldsFor(nextType));
  const result = { type: nextType };

  for (const field of SHARED_FIELDS) {
    if (hasOwn(incoming, field)) {
      result[field] = incoming[field];
    } else if (hasOwn(existing, field)) {
      result[field] = existing[field];
    }
  }

  for (const field of Object.keys(FIELD_TYPES)) {
    if (!owned.has(field)) {
      if (typeChanged || hasOwn(incoming, field)) {
        result[field] = clearedValue(field);
      } else if (hasOwn(existing, field)) {
        result[field] = existing[field];
      }
      continue;
    }

    if (hasOwn(incoming, field)) {
      result[field] = incoming[field];
    } else if (hasOwn(existing, field)) {
      result[field] = existing[field];
    } else if (typeChanged) {
      result[field] = clearedValue(field);
    }
  }

  return result;
}

function zonePresent(value) {
  return typeof value === 'string' && value.trim() !== '';
}

function assertTypeRequirements(type, fields) {
  const normalized = normalizeType(type);
  const source = fields || {};
  // One boating zone without the other is rejected. Neither zone is allowed.
  if (normalized === 'boating') {
    const origin = zonePresent(source.originTimeZone);
    const destination = zonePresent(source.destinationTimeZone);
    if (origin !== destination) {
      return new Error('originTimeZone and destinationTimeZone are required');
    }
    return null;
  }
  if (normalized !== 'flight' && normalized !== 'train_ferry') return null;

  const start = zonePresent(source.startTimeZone) || zonePresent(source.originTimeZone);
  const end = zonePresent(source.endTimeZone) || zonePresent(source.destinationTimeZone);
  if (!start || !end) {
    return new Error('startTimeZone and endTimeZone are required');
  }
  return null;
}

module.exports = {
  ACTIVITY_TYPES,
  specificFieldsFor,
  applyTypeChange,
  assertTypeRequirements,
  activityTypeWriteError,
};
