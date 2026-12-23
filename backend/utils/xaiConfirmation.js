const { normalizeAirportCode } = require('./airports');
const { postXai } = require('./xai');
const { normalizeFlightNumber } = require('./airlines');
const { yearForWeekday, weekdayOfDateInText } = require('./parseConfirmation');
const { logModelAttempt, recordAiUsage } = require('./aiUsage');
const {
  INSUFFICIENT_MESSAGE,
  PASTE_CREDIT_COST,
  usesServerKey,
  getBalance,
  deduct,
} = require('./aiCredits');

const MODEL = 'grok-4.7';
const ENDPOINT = 'https://api.x.ai/v1/responses';

const MONTH_NAMES = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
];

const MONTH_SHORT = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

const TRAVEL_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: [
    'bookingReference',
    'confirmation',
    'origin',
    'destination',
    'originCode',
    'destinationCode',
    'flightNumber',
    'start',
    'end',
    'legs',
  ],
  properties: {
    bookingReference: { type: ['string', 'null'] },
    confirmation: { type: ['string', 'null'] },
    origin: { type: ['string', 'null'] },
    destination: { type: ['string', 'null'] },
    originCode: { type: ['string', 'null'] },
    destinationCode: { type: ['string', 'null'] },
    flightNumber: { type: ['string', 'null'] },
    start: { type: ['string', 'null'] },
    end: { type: ['string', 'null'] },
    legs: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: [
          'direction',
          'flightNumber',
          'origin',
          'destination',
          'originCode',
          'destinationCode',
          'start',
          'end',
        ],
        properties: {
          direction: { type: ['string', 'null'] },
          flightNumber: { type: ['string', 'null'] },
          origin: { type: ['string', 'null'] },
          destination: { type: ['string', 'null'] },
          originCode: { type: ['string', 'null'] },
          destinationCode: { type: ['string', 'null'] },
          start: { type: ['string', 'null'] },
          end: { type: ['string', 'null'] },
        },
      },
    },
  },
};

const HOTEL_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['bookingReference', 'confirmation', 'name', 'start', 'end'],
  properties: {
    bookingReference: { type: ['string', 'null'] },
    confirmation: { type: ['string', 'null'] },
    name: { type: ['string', 'null'] },
    start: { type: ['string', 'null'] },
    end: { type: ['string', 'null'] },
  },
};

function xaiApiKey() {
  const key = process.env.XAI_API_KEY;
  return typeof key === 'string' ? key.trim() : '';
}

// Undefined keeps the server key for direct calls. Null or an unsupported client skips AI.
function apiKeyFromClient(aiClient) {
  if (aiClient === undefined) return xaiApiKey();
  if (!aiClient || aiClient.supported === false) return '';
  const key = aiClient.apiKey;
  return typeof key === 'string' ? key.trim() : '';
}

function hasTokenNumber(source, value) {
  const raw = String(value);
  const padded = raw.padStart(2, '0');
  const body = padded === raw ? raw : `(?:${raw}|${padded})`;
  return new RegExp(`(^|\\D)${body}(\\D|$)`).test(source);
}

function monthInText(source, month) {
  const lower = source.toLowerCase();
  if (lower.includes(MONTH_NAMES[month - 1])) return true;
  if (MONTH_SHORT[month - 1] !== MONTH_NAMES[month - 1]
    && lower.includes(MONTH_SHORT[month - 1])) {
    return true;
  }
  return hasTokenNumber(source, month);
}

function airportCodeValue(value, source) {
  const parsed = normalizeAirportCode(value);
  if (!parsed.code) return '';
  const pattern = new RegExp(`(^|[^A-Za-z])${parsed.code}([^A-Za-z]|$)`, 'i');
  if (!pattern.test(String(source || ''))) return '';
  return parsed.code;
}

function textValue(value, source) {
  const text = String(value ?? '').trim();
  if (!text) return '';
  if (!source.toLowerCase().includes(text.toLowerCase())) return '';
  return text;
}

function dateValue(value, source) {
  const text = String(value ?? '').trim();
  const match = text.match(/^(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2}))?$/);
  if (!match) return '';
  const month = Number(match[2]);
  const day = Number(match[3]);
  const hour = match[4] == null ? null : Number(match[4]);
  const minute = match[5] == null ? null : Number(match[5]);
  if (month < 1 || month > 12 || day < 1 || day > 31) return '';
  if (hour != null && (hour > 23 || minute > 59)) return '';
  const year = Number(match[1]);
  if (!hasTokenNumber(source, year)) {
    const weekday = weekdayOfDateInText(source, month, day);
    if (weekday == null || yearForWeekday(month, day, weekday) !== year) return '';
  }
  if (!monthInText(source, month)) return '';
  if (!hasTokenNumber(source, day)) return '';
  if (hour != null) {
    const hh = String(hour).padStart(2, '0');
    const mm = String(minute).padStart(2, '0');
    const hour12 = hour % 12 === 0 ? 12 : hour % 12;
    const forms = [`${hh}:${mm}`, `${hour}:${mm}`, `${hour12}:${mm}`];
    if (!forms.some((form) => source.includes(form))) return '';
  }
  return hour == null
    ? `${match[1]}-${match[2]}-${match[3]}`
    : `${match[1]}-${match[2]}-${match[3]}T${match[4]}:${match[5]}`;
}

const MONTH_FLIGHT = /^(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)/;

function flightNumberValue(value, source) {
  const parsed = normalizeFlightNumber(value);
  if (!parsed.number || MONTH_FLIGHT.test(parsed.number)) return '';
  const compact = String(source || '').toUpperCase().replace(/[\s-]+/g, '');
  if (compact.includes(parsed.number)) return parsed.number;
  const parts = parsed.number.match(/^([A-Z]+)(\d{1,4}[A-Z]?)$/);
  if (parts && parts[1] === 'DL') {
    const named = new RegExp(
      `(^|[^A-Za-z])delta(?:\\s+air\\s+lines)?\\s+0*${parts[2]}(?!\\d)`,
      'i',
    );
    if (named.test(String(source || ''))) return parsed.number;
  }
  return '';
}

function onlyFound(model, source, type) {
  const found = {};
  const bookingReference = textValue(model.bookingReference, source);
  const confirmation = textValue(model.confirmation, source);
  const start = dateValue(model.start, source);
  const end = dateValue(model.end, source);
  if (bookingReference) found.bookingReference = bookingReference;
  if (confirmation) found.confirmation = confirmation;
  if (start) found.start = start;
  if (end) found.end = end;
  if (isLodgingType(type)) {
    const name = textValue(model.name, source);
    if (name) found.name = name;
    return found;
  }
  const origin = textValue(model.origin, source);
  const destination = textValue(model.destination, source);
  if (origin) found.origin = origin;
  if (destination) found.destination = destination;
  if (type === 'flight') {
    const originCode = airportCodeValue(model.originCode, source);
    const destinationCode = airportCodeValue(model.destinationCode, source);
    if (originCode) found.originCode = originCode;
    if (destinationCode) found.destinationCode = destinationCode;
    const flightNumber = flightNumberValue(model.flightNumber, source);
    if (flightNumber) found.flightNumber = flightNumber;
    const legs = ensureDirections(legsFromModel(model.legs, source));
    if (legs.length >= 2) {
      found.legs = legs;
      const outbound = legs.find((leg) => leg.direction === 'outbound') || legs[0];
      copyMissingLeg(found, outbound);
    } else if (legs.length === 1) {
      copyMissingLeg(found, legs[0]);
    }
  }
  return found;
}

function directionValue(value, source) {
  const text = String(value ?? '').trim().toLowerCase();
  if (text !== 'outbound' && text !== 'return') return '';
  if (!String(source || '').toLowerCase().includes(text)) return '';
  return text;
}

function samePlace(left, right) {
  return String(left || '').trim().toLowerCase() === String(right || '').trim().toLowerCase();
}

function ensureDirections(legs) {
  if (legs.length !== 2 || legs[0].direction || legs[1].direction) return legs;
  const reverses = samePlace(legs[0].destination, legs[1].origin)
    && samePlace(legs[0].origin, legs[1].destination);
  if (!reverses) return legs;
  return [
    { ...legs[0], direction: 'outbound' },
    { ...legs[1], direction: 'return' },
  ];
}

function copyMissingLeg(found, leg) {
  const keys = [
    'flightNumber',
    'origin',
    'destination',
    'originCode',
    'destinationCode',
    'start',
    'end',
  ];
  for (const key of keys) {
    if (!found[key] && leg[key]) found[key] = leg[key];
  }
}

function legsFromModel(value, source) {
  if (!Array.isArray(value)) return [];
  const legs = [];
  for (const raw of value) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) continue;
    const leg = {};
    const direction = directionValue(raw.direction, source);
    const flightNumber = flightNumberValue(raw.flightNumber, source);
    const origin = textValue(raw.origin, source);
    const destination = textValue(raw.destination, source);
    const originCode = airportCodeValue(raw.originCode, source);
    const destinationCode = airportCodeValue(raw.destinationCode, source);
    const start = dateValue(raw.start, source);
    const end = dateValue(raw.end, source);
    if (direction) leg.direction = direction;
    if (flightNumber) leg.flightNumber = flightNumber;
    if (origin) leg.origin = origin;
    if (destination) leg.destination = destination;
    if (originCode) leg.originCode = originCode;
    if (destinationCode) leg.destinationCode = destinationCode;
    if (start) leg.start = start;
    if (end) leg.end = end;
    if (flightNumber || origin || destination || originCode || destinationCode || start || end) {
      legs.push(leg);
    }
  }
  return legs;
}

function outputText(data) {
  if (!data || typeof data !== 'object') return '';
  if (typeof data.output_text === 'string') return data.output_text;
  const output = Array.isArray(data.output) ? data.output : [];
  const chunks = [];
  for (const item of output) {
    const content = Array.isArray(item && item.content) ? item.content : [];
    for (const part of content) {
      if (part && typeof part.text === 'string') chunks.push(part.text);
    }
  }
  return chunks.join('');
}

function parseModelJson(raw) {
  const text = String(raw || '')
    .trim()
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/, '');
  if (!text) return null;
  const data = JSON.parse(text);
  if (!data || typeof data !== 'object' || Array.isArray(data)) return null;
  return data;
}

function isLodgingType(type) {
  return String(type || '').trim().toLowerCase() === 'lodging';
}

function promptFor(text, type) {
  const lodging = isLodgingType(type);
  const kind = lodging ? 'hotel' : ((type === 'train' || type === 'train_ferry') ? 'train' : type);
  const fields = lodging
    ? 'booking reference, confirmation, name, start, and end'
    : 'booking reference, confirmation, origin, destination, originCode, destinationCode, flightNumber, start, and end';
  const placeRule = lodging
    ? 'Do not return an origin or a destination.'
    : 'Copy origin and destination as written. When a three-letter airport code is written, put it in originCode or destinationCode. When a flight number such as DL1234 is written, put it in flightNumber.';
  const lines = [
    `Read this ${kind} confirmation.`,
    `Return only ${fields} when that value is written in the text.`,
    'Booking reference and confirmation are different fields.',
    placeRule,
    'Copy codes and place names as written.',
    'For start and end, use YYYY-MM-DDTHH:mm when a time is written, and YYYY-MM-DD when only a date is written.',
    'Use null when a value is not written. Do not guess.',
  ];
  if (type === 'flight') {
    lines.push(
      'The text may be a schedule-change notice, such as "Your New Flight Info" or "UPDATE - CHANGE", rather than a new booking.',
      'Use the new itinerary. Ignore original, previous, and old times.',
      'When a line says "Delta 2063", the flightNumber is DL2063.',
      'A date such as "Sun, Feb 07" has no year. Use the year in which that weekday falls.',
      'Under each "UPDATE - CHANGE", the first flight block is the new itinerary and the next block is the previous flight. Use only the first block. Do not use the seat list.',
      'When the new flights reverse each other, put the first in legs as outbound and the second as return, and copy the outbound flight into the top-level fields.',
      'When there is only one flight, return an empty legs array.',
      'Put a confirmation number such as HBBMCN in confirmation. Leave airport codes null when no three-letter code is written.',
      'Example:',
      'Trip Confirmation #HBBMCN',
      'Your New Flight Info',
      'UPDATE - CHANGE',
      'Delta 2063',
      'Sun, Feb 07',
      'Atlanta',
      '10:00 AM',
      'Hayden',
      '11:40 AM',
      'Delta 2063',
      'Sun, Feb 07',
      'Atlanta',
      '10:41 AM',
      'Hayden',
      '12:21 PM',
      'UPDATE - CHANGE',
      'Delta 2063',
      'Sat, Feb 13',
      'Hayden',
      '12:00 PM',
      'Atlanta',
      '05:10 PM',
      'Delta 2063',
      'Sat, Feb 13',
      'Hayden',
      '01:28 PM',
      'Atlanta',
      '06:38 PM',
      'For that example, confirmation is HBBMCN, flightNumber is DL2063, origin is Atlanta, destination is Hayden, start is 2027-02-07T10:00, end is 2027-02-07T11:40, and the return leg is Hayden to Atlanta from 2027-02-13T12:00 to 2027-02-13T17:10. Ignore 10:41 AM, 12:21 PM, 01:28 PM, and 06:38 PM.',
    );
  }
  lines.push('', text);
  return lines.join('\n');
}

function insufficientPaste() {
  return { insufficientCredits: true };
}

async function noteInsufficientCredits(usage) {
  await recordAiUsage({
    userId: usage && usage.userId,
    planId: usage && usage.planId,
    feature: (usage && usage.feature) || 'paste',
    provider: 'server',
    usedUserKey: false,
    success: false,
    error: INSUFFICIENT_MESSAGE,
  });
}

// Null means the model call failed. An object, including {}, means it succeeded.
// { insufficientCredits: true } means the server key was not called.
async function confirmationFieldsFromModel(text, type, aiClient, usage) {
  const key = apiKeyFromClient(aiClient);
  if (!key) return null;
  const charge = usesServerKey(aiClient);
  if (charge) {
    const balance = await getBalance(usage && usage.userId);
    if (balance < PASTE_CREDIT_COST) {
      await noteInsufficientCredits(usage);
      return insufficientPaste();
    }
  }
  const hotel = isLodgingType(type);
  try {
    const response = await postXai({
      endpoint: ENDPOINT,
      body: {
        model: MODEL,
        input: promptFor(text, type),
        text: {
          format: {
            type: 'json_schema',
            name: hotel ? 'hotel_confirmation' : 'trip_confirmation',
            strict: true,
            schema: hotel ? HOTEL_SCHEMA : TRAVEL_SCHEMA,
          },
        },
      },
      headers: {
        Authorization: `Bearer ${key}`,
        'Content-Type': 'application/json',
      },
      timeout: 60000,
      userId: usage && usage.userId,
      planId: usage && usage.planId,
      function: 'CONFIRMATION',
    });
    const model = parseModelJson(outputText(response && response.data));
    if (!model) {
      await logModelAttempt(usage, {
        aiClient,
        data: response && response.data,
        fallbackModel: MODEL,
        success: false,
        error: 'invalid model response',
        secret: key,
      });
      return null;
    }
    if (charge) {
      const paid = await deduct(usage && usage.userId, PASTE_CREDIT_COST);
      if (!paid.ok) {
        await noteInsufficientCredits(usage);
        return insufficientPaste();
      }
    }
    await logModelAttempt(usage, {
      aiClient,
      data: response && response.data,
      fallbackModel: MODEL,
      success: true,
      secret: key,
    });
    return onlyFound(model, String(text || ''), type);
  } catch (error) {
    const timedOut = modelTimedOut(error);
    const message = timedOut
      ? 'timeout'
      : (error && error.message ? error.message : 'request failed');
    console.error('Confirmation model failed:', message);
    await logModelAttempt(usage, {
      aiClient,
      data: error && error.response && error.response.data,
      fallbackModel: MODEL,
      success: false,
      error: message,
      secret: key,
    });
    if (timedOut) return { error: 'timeout' };
    return null;
  }
}

function modelTimedOut(error) {
  if (!error) return false;
  if (error.code === 'ECONNABORTED' || error.code === 'ETIMEDOUT') return true;
  return String(error.message || '').toLowerCase().includes('timeout');
}

module.exports = { xaiApiKey, apiKeyFromClient, confirmationFieldsFromModel };
