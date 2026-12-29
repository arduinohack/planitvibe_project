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
// train, boating, and ferry also keep one origin, one destination, and their time zones.
// originGooglePlaceId and destinationGooglePlaceId stay on every type that
// keeps origin and destination. Drive and types without that pair clear them.
// flight keeps those zones on the activity and the place names on its legs.
const ACTIVITY_TYPES = [
  'flight',
  'train',
  'drive',
  'boating',
  'ferry',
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
  originTimeZone: ['flight', 'train', 'boating', 'ferry'],
  destinationTimeZone: ['flight', 'train', 'boating', 'ferry'],
  gate: ['flight'],
  baggageClaim: ['flight'],
  roomNumber: ['lodging', 'ceremony', 'reception'],
  ignoreOverlaps: ['lodging', 'cruise'],
  customType: ['custom'],
  origin: ['shuttle', 'train', 'cruise', 'boating', 'ferry'],
  originGooglePlaceId: ['shuttle', 'train', 'cruise', 'boating', 'ferry'],
  originCountry: ['shuttle'],
  destination: ['shuttle', 'train', 'cruise', 'boating', 'ferry'],
  destinationGooglePlaceId: ['shuttle', 'train', 'cruise', 'boating', 'ferry'],
  confirmation: ['shuttle', 'flight', 'train', 'cruise', 'lodging'],
};

const CLEARED_VALUE = {
  customType: '',
  ignoreOverlaps: false,
};

// Flight, Train, Boating, and Ferry share one origin and destination pair.
const TRAVEL_ENDPOINT_TYPES = new Set(['flight', 'train', 'boating', 'ferry']);

// Only Hotel/Lodging and Cruise keep a checked ignore-overlaps flag.
function stayIgnoreValue(type, value) {
  const normalized = normalizeType(type);
  if (normalized !== 'lodging' && normalized !== 'cruise') return false;
  return value === true;
}

function normalizeType(type) {
  const normalized = typeof type === 'string' ? type.trim().toLowerCase() : '';
  // train_ferry is the previous stored value. Reads still treat it as train.
  if (normalized === 'train_ferry' || normalized === 'trainferry') return 'train';
  return normalized;
}

// New writes store train. train_ferry is accepted and rewritten to train.
function canonicalStoredType(type) {
  if (normalizeType(type) === 'train') return 'train';
  return type;
}

// Retired stored values. drive is Drive. lodging is Hotel/Lodging.
function activityTypeWriteError(type) {
  const normalized = normalizeType(type);
  if (normalized === 'car') return 'Activity type car is no longer valid';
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
  const result = { type: canonicalStoredType(nextType) };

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

  keepTravelEndpoints(existing, incoming, nextType, typeChanged, owned, result);
  result.ignoreOverlaps = stayIgnoreValue(result.type, result.ignoreOverlaps);
  return result;
}

function textValue(value) {
  return typeof value === 'string' ? value.trim() : '';
}

function legEndpointText(activity) {
  const legs = Array.isArray(activity.legs) ? activity.legs : [];
  if (legs.length === 0) {
    return { origin: '', destination: '', originTimeZone: '', destinationTimeZone: '' };
  }
  const first = legs[0] && typeof legs[0] === 'object' ? legs[0] : {};
  const last = legs[legs.length - 1] && typeof legs[legs.length - 1] === 'object'
    ? legs[legs.length - 1]
    : {};
  return {
    origin: textValue(first.origin),
    destination: textValue(last.destination),
    originTimeZone: textValue(first.originTimeZone),
    destinationTimeZone: textValue(last.destinationTimeZone),
  };
}

// A blank activity field is filled from the flight legs when the type stays
// flight, train, boating, or ferry. An explicit incoming value wins.
function keepTravelEndpoints(existing, incoming, nextType, typeChanged, owned, result) {
  if (!typeChanged) return;
  const previous = normalizeType(existing.type);
  const next = normalizeType(nextType);
  if (!TRAVEL_ENDPOINT_TYPES.has(previous) || !TRAVEL_ENDPOINT_TYPES.has(next)) return;
  const fromLegs = legEndpointText(existing);
  for (const field of ['origin', 'destination', 'originTimeZone', 'destinationTimeZone']) {
    if (!owned.has(field)) continue;
    if (hasOwn(incoming, field)) continue;
    if (textValue(result[field])) continue;
    if (!fromLegs[field]) continue;
    result[field] = fromLegs[field];
  }
}

function zonePresent(value) {
  return typeof value === 'string' && value.trim() !== '';
}

function assertTypeRequirements(type, fields) {
  const normalized = normalizeType(type);
  const source = fields || {};
  // One Train, Boating, or Ferry zone without the other is rejected. Neither is allowed.
  if (normalized === 'boating' || normalized === 'train' || normalized === 'ferry') {
    const origin = zonePresent(source.originTimeZone);
    const destination = zonePresent(source.destinationTimeZone);
    if (origin !== destination) {
      return new Error('originTimeZone and destinationTimeZone are required');
    }
    return null;
  }
  if (normalized !== 'flight') return null;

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
  canonicalStoredType,
  stayIgnoreValue,
};
