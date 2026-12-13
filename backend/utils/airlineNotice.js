const axios = require('axios');
const { DateTime } = require('luxon');
const { Event } = require('../models/Event');
const { normalizeAirportCode } = require('./airports');
const { normalizeFlightNumber } = require('./airlines');
const { apiKeyFromClient } = require('./xaiConfirmation');
const { logModelAttempt, recordAiUsage } = require('./aiUsage');
const { updateActivity } = require('../routes/events');
const { XAI_ENDPOINT, XAI_MODEL } = require('./aiCommand');
const {
  INSUFFICIENT_MESSAGE,
  NOTICE_CREDIT_COST,
  usesServerKey,
  getBalance,
  deduct,
} = require('./aiCredits');

const NOT_CONFIGURED = 'AI is not configured';
const NO_MATCH = 'No matching flights';
const NOTICE_LIMIT = 20;

// The model compares the raw notice to the plan's flights. This file does not
// parse airline wording. Propose returns updates and does not write. Apply
// writes only the flights the user kept, through the activity update path.

const NOTICE_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['updates', 'unmatched'],
  properties: {
    updates: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: [
          'activityId',
          'reason',
          'flightNumber',
          'origin',
          'destination',
          'start',
          'end',
          'bookingReference',
        ],
        properties: {
          activityId: { type: 'string' },
          reason: { type: 'string' },
          flightNumber: { type: 'string' },
          origin: { type: 'string' },
          destination: { type: 'string' },
          start: { type: 'string' },
          end: { type: 'string' },
          bookingReference: { type: 'string' },
        },
      },
    },
    unmatched: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['flightNumber', 'origin', 'destination', 'start', 'end', 'reason'],
        properties: {
          flightNumber: { type: 'string' },
          origin: { type: 'string' },
          destination: { type: 'string' },
          start: { type: 'string' },
          end: { type: 'string' },
          reason: { type: 'string' },
        },
      },
    },
  },
};

function clip(value, max) {
  const text = String(value ?? '').replace(/\s+/g, ' ').trim();
  if (!text) return '';
  if (text.length <= max) return text;
  return text.slice(0, max).trim();
}

function cell(value) {
  return clip(value, 80).replace(/\|/g, '/');
}

function sameText(left, right) {
  return clip(left, 300).toLowerCase() === clip(right, 300).toLowerCase();
}

function confirmationCode(value) {
  const text = clip(value, 20);
  if (!text || /\s/.test(text)) return '';
  return text.toUpperCase();
}

function asObject(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  return value;
}

function validZone(zone) {
  const name = typeof zone === 'string' ? zone.trim() : '';
  if (name && DateTime.now().setZone(name).isValid) return name;
  return 'UTC';
}

function wallStamp(value, zone) {
  if (!value) return '';
  const date = value instanceof Date ? value : new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  const local = DateTime.fromJSDate(date, { zone: 'utc' }).setZone(validZone(zone));
  if (!local.isValid) return '';
  return local.toFormat("yyyy-MM-dd'T'HH:mm");
}

function wallOrBlank(value) {
  const text = clip(value, 25);
  const match = /^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2})(?::\d{2})?$/.exec(text);
  if (!match) return '';
  return match[1];
}

function wallToIso(stamp, zone) {
  const text = wallOrBlank(stamp);
  if (!text) return '';
  const parsed = DateTime.fromISO(text, { zone: validZone(zone) });
  if (!parsed.isValid) return '';
  return parsed.toUTC().toISO() || '';
}

function isoOf(value) {
  if (!value) return '';
  const date = value instanceof Date ? value : new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return date.toISOString();
}

function storedCode(value) {
  const parsed = normalizeAirportCode(value || '');
  if (parsed.error) return '';
  return parsed.code || '';
}

function storedNumber(value) {
  const parsed = normalizeFlightNumber(value || '');
  if (parsed.error) return '';
  return parsed.number || '';
}

function modelOutputText(data) {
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

function parseModelObject(raw) {
  const text = String(raw || '')
    .trim()
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/, '');
  if (!text) return null;
  try {
    const data = JSON.parse(text);
    if (!data || typeof data !== 'object' || Array.isArray(data)) return null;
    return data;
  } catch (_) {
    return null;
  }
}

function noticeTimedOut(error) {
  if (!error) return false;
  if (error.code === 'ECONNABORTED' || error.code === 'ETIMEDOUT') return true;
  return String(error.message || '').toLowerCase().includes('timeout');
}

function isFlight(activity) {
  return String(activity && activity.type || '').trim().toLowerCase() === 'flight';
}

async function loadFlights(planId) {
  const rows = await Event.find({ planId })
    .select('_id type origin destination bookingReference startTime endTime startTimeZone endTimeZone timeZone originTimeZone destinationTimeZone legs')
    .lean();
  const flights = rows.filter(isFlight);
  flights.sort((left, right) => {
    const leftTime = left.startTime ? new Date(left.startTime).getTime() : 0;
    const rightTime = right.startTime ? new Date(right.startTime).getTime() : 0;
    if (leftTime !== rightTime) return leftTime - rightTime;
    return String(left._id).localeCompare(String(right._id));
  });
  return flights;
}

function legZone(leg, activity, end) {
  const fromLeg = end
    ? (leg && leg.destinationTimeZone)
    : (leg && leg.originTimeZone);
  const fromActivity = end
    ? (activity.endTimeZone || activity.destinationTimeZone)
    : (activity.startTimeZone || activity.originTimeZone || activity.timeZone);
  return validZone(fromLeg || fromActivity || activity.timeZone);
}

function flightSummary(activity) {
  const legs = Array.isArray(activity.legs) ? activity.legs : [];
  const first = legs[0] || {};
  const originZone = legZone(first, activity, false);
  const destinationZone = legZone(first, activity, true);
  const start = wallStamp(first.departure || activity.startTime, originZone);
  const end = wallStamp(first.arrival || activity.endTime, destinationZone);
  return {
    id: String(activity._id),
    flightNumber: storedNumber(first.flightNumber),
    date: start.length >= 10 ? start.slice(0, 10) : '',
    origin: clip(first.origin || activity.origin, 80),
    destination: clip(first.destination || activity.destination, 80),
    bookingReference: confirmationCode(activity.bookingReference),
    start,
    end,
    originZone,
    destinationZone,
  };
}

function flightLine(summary) {
  return [
    summary.id,
    cell(summary.flightNumber),
    cell(summary.date),
    cell(summary.origin),
    cell(summary.destination),
    cell(summary.start),
    cell(summary.end),
  ].join(' | ');
}

function noticePrompt(summaries, text) {
  const lines = [
    'Compare the airline notice to these flights. Propose updates for flights whose schedule changed.',
    'Copy activityId from the list. Do not invent an activity id.',
    'start and end are the new local times as YYYY-MM-DDTHH:mm with no time zone suffix.',
    'When the notice gives a month and day but no year, use the year from the listed flight you matched.',
    'When the notice shows a new itinerary and a previous itinerary, use the new times.',
    'bookingReference is the confirmation or booking-reference code in the notice.',
    'Read the code that follows "Confirmation #" or similar wording, such as "Booking reference" or "Confirmation code".',
    'Example: "Trip Confirmation #HBBMCN" means bookingReference is HBBMCN.',
    'Put that same code on each update. Use an empty string when the notice has no code.',
    'Ignore seat assignments.',
    'Put a notice flight that is not on this plan in unmatched. Do not invent flights.',
    'If nothing in the notice matches these flights, return empty updates and empty unmatched.',
    'reason is one short sentence.',
    '',
    'Flights (id | flightNumber | date | origin | destination | start | end):',
  ];
  for (const summary of summaries) lines.push(flightLine(summary));
  lines.push('', 'Notice:', text);
  return lines.join('\n');
}

function proposalChange(summary, raw) {
  const flightNumber = storedNumber(raw.flightNumber);
  const origin = clip(raw.origin, 200);
  const destination = clip(raw.destination, 200);
  const start = wallOrBlank(raw.start);
  const end = wallOrBlank(raw.end);
  const bookingReference = confirmationCode(raw.bookingReference);
  const numberChanged = Boolean(flightNumber) && flightNumber !== summary.flightNumber;
  const originChanged = Boolean(origin) && !sameText(origin, summary.origin);
  const destinationChanged = Boolean(destination) && !sameText(destination, summary.destination);
  const startChanged = Boolean(start) && start !== summary.start;
  const endChanged = Boolean(end) && end !== summary.end;
  const referenceChanged = Boolean(bookingReference) && bookingReference !== summary.bookingReference;
  if (!numberChanged && !originChanged && !destinationChanged && !startChanged && !endChanged && !referenceChanged) {
    return null;
  }
  return {
    activityId: summary.id,
    reason: clip(raw.reason, 240) || 'Schedule change',
    flightNumber: flightNumber || summary.flightNumber,
    origin: origin || summary.origin,
    destination: destination || summary.destination,
    start: start || summary.start,
    end: end || summary.end,
    bookingReference,
  };
}

function unmatchedLeg(raw) {
  const source = asObject(raw);
  if (!source) return null;
  const number = storedNumber(source.flightNumber);
  const item = {
    flightNumber: number,
    origin: clip(source.origin, 200),
    destination: clip(source.destination, 200),
    start: wallOrBlank(source.start),
    end: wallOrBlank(source.end),
    reason: clip(source.reason, 240) || 'Not on this plan',
  };
  if (!item.flightNumber && !item.origin && !item.destination && !item.start && !item.end) {
    return null;
  }
  return item;
}

function proposalsFromModel(parsed, summaries) {
  const byId = new Map(summaries.map((row) => [row.id, row]));
  const updates = [];
  const seen = new Set();
  const rawUpdates = Array.isArray(parsed.updates) ? parsed.updates : [];
  for (const raw of rawUpdates) {
    const source = asObject(raw);
    if (!source) continue;
    const id = clip(source.activityId, 80);
    const summary = byId.get(id);
    if (!summary || seen.has(id)) continue;
    seen.add(id);
    const change = proposalChange(summary, source);
    if (!change) continue;
    updates.push(change);
    if (updates.length >= NOTICE_LIMIT) break;
  }
  const unmatched = [];
  const rawUnmatched = Array.isArray(parsed.unmatched) ? parsed.unmatched : [];
  for (const raw of rawUnmatched) {
    const item = unmatchedLeg(raw);
    if (!item) continue;
    unmatched.push(item);
    if (unmatched.length >= NOTICE_LIMIT) break;
  }
  return { updates, unmatched };
}

function readNotice(parsed) {
  if (!parsed || !Array.isArray(parsed.updates) || !Array.isArray(parsed.unmatched)) return null;
  return parsed;
}

async function askNoticeModel(prompt, key) {
  console.log(new Date().toISOString(), 'match-airline-notice START');
  try {
    const response = await axios.post(
      XAI_ENDPOINT,
      {
        model: XAI_MODEL,
        input: prompt,
        text: {
          format: {
            type: 'json_schema',
            name: 'airline_notice',
            strict: true,
            schema: NOTICE_SCHEMA,
          },
        },
      },
      {
        headers: {
          Authorization: `Bearer ${key}`,
          'Content-Type': 'application/json',
        },
        timeout: 90000,
        validateStatus: () => true,
      },
    );
    console.log(new Date().toISOString(), 'match-airline-notice RESULT', JSON.stringify(response));
    console.log(new Date().toISOString(), 'match-airline-notice END', 'ok');
    const status = response && response.status;
    const ok = Boolean(response && status >= 200 && status < 300);
    const parsed = ok ? parseModelObject(modelOutputText(response && response.data)) : null;
    return {
      ok: Boolean(ok && parsed),
      parsed,
      data: response && response.data,
      error: ok ? 'invalid model response' : `status ${status || 0}`,
    };
  } catch (error) {
    console.log(new Date().toISOString(), 'match-airline-notice END', error.message);
    const timedOut = noticeTimedOut(error);
    const message = timedOut
      ? 'timeout'
      : (error && error.message ? error.message : 'request failed');
    console.error('Airline notice model failed:', message);
    return {
      ok: false,
      timeout: timedOut,
      data: error && error.response && error.response.data,
      error: message,
    };
  }
}

async function noteInsufficient(userId, planId) {
  await recordAiUsage({
    userId,
    planId,
    feature: 'airline-notice',
    provider: 'server',
    usedUserKey: false,
    success: false,
    error: INSUFFICIENT_MESSAGE,
  });
}

async function noteAttempt(usage, outcome) {
  await logModelAttempt(usage, {
    aiClient: usage && usage.aiClient,
    data: outcome && outcome.data,
    fallbackModel: XAI_MODEL,
    success: Boolean(outcome && outcome.success),
    error: outcome && outcome.error,
    secret: outcome && outcome.secret,
  });
}

async function proposeAirlineNotice({ plan, text, aiClient, userId }) {
  const planId = String(plan && plan._id || '');
  const flights = await loadFlights(planId);
  if (!flights.length) {
    return {
      status: 200,
      body: { message: NO_MATCH, updates: [], unmatched: [] },
    };
  }

  const usage = {
    userId: String(userId || ''),
    planId,
    feature: 'airline-notice',
    aiClient,
  };
  const modelKey = apiKeyFromClient(aiClient);
  if (!modelKey) return { status: 503, message: NOT_CONFIGURED };

  const serverCharge = usesServerKey(aiClient);
  if (serverCharge) {
    const balance = await getBalance(userId);
    if (balance < NOTICE_CREDIT_COST) {
      await noteInsufficient(userId, planId);
      return { status: 402, message: INSUFFICIENT_MESSAGE };
    }
  }

  const summaries = flights.map(flightSummary);
  const asked = await askNoticeModel(noticePrompt(summaries, text), modelKey);
  if (asked.timeout) {
    await noteAttempt(usage, {
      data: asked.data,
      success: false,
      error: 'timeout',
      secret: modelKey,
    });
    return { status: 200, body: { error: 'timeout' } };
  }
  const parsed = asked.ok ? readNotice(asked.parsed) : null;
  if (!parsed) {
    await noteAttempt(usage, {
      data: asked.data,
      success: false,
      error: asked.error || 'invalid model response',
      secret: modelKey,
    });
    return { status: 200, body: { error: 'no_fields' } };
  }

  if (serverCharge) {
    const paid = await deduct(userId, NOTICE_CREDIT_COST);
    if (!paid.ok) {
      await noteInsufficient(userId, planId);
      return { status: 402, message: INSUFFICIENT_MESSAGE };
    }
  }

  await noteAttempt(usage, {
    data: asked.data,
    success: true,
    secret: modelKey,
  });
  const built = proposalsFromModel(parsed, summaries);
  if (!built.updates.length) {
    return {
      status: 200,
      body: { message: NO_MATCH, updates: [], unmatched: built.unmatched },
    };
  }
  return { status: 200, body: built };
}

function copyLeg(leg, activity) {
  const source = leg && typeof leg === 'object' ? leg : {};
  const originZone = legZone(source, activity, false);
  const destinationZone = legZone(source, activity, true);
  return {
    origin: clip(source.origin, 200),
    originCode: storedCode(source.originCode),
    originTimeZone: originZone,
    destination: clip(source.destination, 200),
    destinationCode: storedCode(source.destinationCode),
    destinationTimeZone: destinationZone,
    flightNumber: storedNumber(source.flightNumber),
    departure: isoOf(source.departure) || isoOf(activity.startTime),
    arrival: isoOf(source.arrival) || isoOf(activity.endTime),
  };
}

function matchLegIndex(legs, flightNumber) {
  const number = storedNumber(flightNumber);
  if (!number) return 0;
  for (let index = 0; index < legs.length; index += 1) {
    if (storedNumber(legs[index] && legs[index].flightNumber) === number) return index;
  }
  return 0;
}

function applyLegChange(payload, change) {
  const next = { ...payload };
  const origin = clip(change.origin, 200);
  if (origin) {
    if (!sameText(origin, next.origin)) next.originCode = '';
    next.origin = origin;
  }
  const destination = clip(change.destination, 200);
  if (destination) {
    if (!sameText(destination, next.destination)) next.destinationCode = '';
    next.destination = destination;
  }
  const number = storedNumber(change.flightNumber);
  if (number) next.flightNumber = number;
  const start = clip(change.start, 40);
  if (start) {
    const iso = wallToIso(start, next.originTimeZone);
    if (!iso) return { error: true };
    next.departure = iso;
  }
  const end = clip(change.end, 40);
  if (end) {
    const iso = wallToIso(end, next.destinationTimeZone);
    if (!iso) return { error: true };
    next.arrival = iso;
  }
  return { payload: next };
}

function legsForUpdate(activity, change) {
  const existing = Array.isArray(activity.legs) ? activity.legs : [];
  const base = existing.length ? existing : [{}];
  const index = matchLegIndex(base, change.flightNumber);
  const legs = base.map((leg) => copyLeg(leg, activity));
  const changed = applyLegChange(legs[index], change);
  if (changed.error) return { error: true };
  if (!changed.payload.departure || !changed.payload.arrival) return { error: true };
  legs[index] = changed.payload;
  return { legs };
}

async function applyAirlineNotice({ planId, callerId, updates }) {
  if (!Array.isArray(updates) || updates.length === 0) {
    return { status: 400, body: { message: 'Choose at least one change' } };
  }
  const flights = await loadFlights(planId);
  const byId = new Map(flights.map((row) => [String(row._id), row]));
  const prepared = [];
  for (const raw of updates) {
    const change = asObject(raw);
    if (!change) {
      return { status: 400, body: { message: 'Choose a flight on this plan' } };
    }
    const activityId = clip(change.activityId, 80);
    const activity = byId.get(activityId);
    if (!activity) {
      return { status: 400, body: { message: 'Choose a flight on this plan' } };
    }
    const legs = legsForUpdate(activity, change);
    if (legs.error) {
      return { status: 400, body: { message: 'A proposed time is not valid' } };
    }
    const body = { legs: legs.legs };
    const bookingReference = confirmationCode(change.bookingReference);
    if (bookingReference) body.bookingReference = bookingReference;
    prepared.push({
      id: activityId,
      start: activity.startTime ? new Date(activity.startTime).getTime() : 0,
      body,
    });
  }
  // Earlier flights first, so a later selected flight is saved after a joined shift.
  prepared.sort((left, right) => {
    if (left.start !== right.start) return left.start - right.start;
    return left.id.localeCompare(right.id);
  });
  const updated = [];
  for (const item of prepared) {
    const result = await updateActivity(callerId, item.id, item.body);
    if (result.status !== 200) {
      return { status: result.status, body: result.body };
    }
    updated.push(item.id);
  }
  return { status: 200, body: { updated } };
}

module.exports = {
  proposeAirlineNotice,
  applyAirlineNotice,
  XAI_ENDPOINT,
  XAI_MODEL,
};
