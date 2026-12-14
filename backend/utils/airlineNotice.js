const { DateTime } = require('luxon');
const { postXai } = require('./xai');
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
const EXTRACT_TIMEOUT = 90000;

// Extraction asks the model only for flight legs. Matching those legs to the
// plan is local. Propose does not write. Apply writes the flights the user kept.

const LEG_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['legs'],
  properties: {
    legs: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: [
          'flightNumber',
          'date',
          'origin',
          'destination',
          'originCode',
          'destinationCode',
          'start',
          'end',
          'confirmation',
        ],
        properties: {
          flightNumber: { type: 'string' },
          date: { type: 'string' },
          origin: { type: 'string' },
          destination: { type: 'string' },
          originCode: { type: 'string' },
          destinationCode: { type: 'string' },
          start: { type: 'string' },
          end: { type: 'string' },
          confirmation: { type: 'string' },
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

function flightSummary(activity, leg) {
  const legs = Array.isArray(activity.legs) ? activity.legs : [];
  const first = leg || legs[0] || {};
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
    originCode: storedCode(first.originCode),
    destinationCode: storedCode(first.destinationCode),
    bookingReference: confirmationCode(activity.bookingReference),
    start,
    end,
    originZone,
    destinationZone,
  };
}

function dateOnly(value) {
  const text = clip(value, 10);
  return /^\d{4}-\d{2}-\d{2}$/.test(text) ? text : '';
}

function extractPrompt(text) {
  return [
    'Extract the new flight legs from this airline notice.',
    'Each leg has flightNumber, date, origin, destination, originCode, destinationCode, start, end, and confirmation.',
    'date is the departure date as YYYY-MM-DD.',
    'start and end are local times as YYYY-MM-DDTHH:mm with no time zone suffix.',
    'When the notice gives a weekday, month, and day but no year, use the nearest year in which that weekday falls on that date.',
    'When the notice shows a new itinerary and a previous itinerary, return only the new times.',
    'flightNumber is the airline code plus the number, such as DL2063.',
    'originCode and destinationCode are three-letter airport codes only when the notice writes them. Otherwise use an empty string.',
    'confirmation is the confirmation or booking-reference code.',
    'Read the code that follows "Confirmation #" or similar wording, such as "Booking reference" or "Confirmation code".',
    'Example: "Trip Confirmation #HBBMCN" means confirmation is HBBMCN.',
    'Put that same code on every leg. Use an empty string when the notice has no code.',
    'Ignore seat assignments.',
    'Return an empty legs array when the notice has no flights.',
    '',
    'Notice:',
    text,
  ].join('\n');
}

function extractedLeg(raw) {
  const source = asObject(raw);
  if (!source) return null;
  const start = wallOrBlank(source.start);
  const end = wallOrBlank(source.end);
  const leg = {
    flightNumber: storedNumber(source.flightNumber),
    date: dateOnly(source.date) || (start.length >= 10 ? start.slice(0, 10) : ''),
    origin: clip(source.origin, 200),
    destination: clip(source.destination, 200),
    originCode: storedCode(source.originCode),
    destinationCode: storedCode(source.destinationCode),
    start,
    end,
    confirmation: confirmationCode(source.confirmation),
  };
  if (!leg.flightNumber && !leg.origin && !leg.destination && !leg.originCode
    && !leg.destinationCode && !leg.start && !leg.end) {
    return null;
  }
  return leg;
}

function legsFromModel(parsed) {
  if (!parsed || !Array.isArray(parsed.legs)) return null;
  const legs = [];
  for (const raw of parsed.legs) {
    const leg = extractedLeg(raw);
    if (!leg) continue;
    legs.push(leg);
    if (legs.length >= NOTICE_LIMIT) break;
  }
  return legs;
}

function flightCandidates(activities) {
  const rows = [];
  const list = Array.isArray(activities) ? activities : [];
  for (const activity of list) {
    if (!isFlight(activity)) continue;
    const legs = Array.isArray(activity.legs) && activity.legs.length ? activity.legs : [{}];
    for (const leg of legs) rows.push(flightSummary(activity, leg));
  }
  return rows;
}

function takeMatch(candidates, used, ready) {
  for (const row of candidates) {
    if (used.has(row.id)) continue;
    if (ready(row)) return row;
  }
  return null;
}

function proposalFromMatch(summary, leg) {
  const flightNumber = leg.flightNumber || summary.flightNumber;
  const origin = leg.origin || summary.origin;
  const destination = leg.destination || summary.destination;
  const start = leg.start || summary.start;
  const end = leg.end || summary.end;
  const bookingReference = leg.confirmation;
  const numberChanged = Boolean(leg.flightNumber) && leg.flightNumber !== summary.flightNumber;
  const originChanged = Boolean(leg.origin) && !sameText(leg.origin, summary.origin);
  const destinationChanged = Boolean(leg.destination) && !sameText(leg.destination, summary.destination);
  const startChanged = Boolean(leg.start) && leg.start !== summary.start;
  const endChanged = Boolean(leg.end) && leg.end !== summary.end;
  const referenceChanged = Boolean(bookingReference) && bookingReference !== summary.bookingReference;
  if (!numberChanged && !originChanged && !destinationChanged && !startChanged && !endChanged && !referenceChanged) {
    return null;
  }
  return {
    activityId: summary.id,
    reason: 'Schedule change',
    flightNumber,
    origin,
    destination,
    start,
    end,
    bookingReference,
  };
}

function unmatchedFromLeg(leg) {
  const item = {
    flightNumber: leg.flightNumber || '',
    origin: leg.origin || '',
    destination: leg.destination || '',
    start: leg.start || '',
    end: leg.end || '',
    reason: 'Not on this plan',
  };
  if (!item.flightNumber && !item.origin && !item.destination && !item.start && !item.end) {
    return null;
  }
  return item;
}

function activityPlanDate(activity, zone) {
  const legs = Array.isArray(activity && activity.legs) ? activity.legs : [];
  const start = (activity && activity.startTime) || (legs[0] && legs[0].departure);
  if (!start) return '';
  const date = start instanceof Date ? start : new Date(start);
  if (Number.isNaN(date.getTime())) return '';
  const local = DateTime.fromJSDate(date, { zone: 'utc' }).setZone(validZone(zone));
  if (!local.isValid) return '';
  return local.toISODate() || '';
}

function dateCandidates(activities, used, date, zone) {
  const choices = [];
  const seen = new Set();
  const list = Array.isArray(activities) ? activities : [];
  for (const activity of list) {
    if (!isFlight(activity)) continue;
    const id = String(activity && activity._id || '');
    if (!id || used.has(id) || seen.has(id)) continue;
    if (activityPlanDate(activity, zone) !== date) continue;
    seen.add(id);
    const legs = Array.isArray(activity.legs) ? activity.legs : [];
    const summary = flightSummary(activity, legs[0] || {});
    choices.push({
      activityId: summary.id,
      flightNumber: summary.flightNumber || '',
      origin: summary.origin || '',
      destination: summary.destination || '',
      start: summary.start || '',
      end: summary.end || '',
    });
    if (choices.length >= NOTICE_LIMIT) break;
  }
  return choices;
}

function dateOptionFromLeg(leg, candidates) {
  return {
    flightNumber: leg.flightNumber || '',
    origin: leg.origin || '',
    destination: leg.destination || '',
    start: leg.start || '',
    end: leg.end || '',
    bookingReference: confirmationCode(leg.confirmation),
    date: leg.date || '',
    candidates,
  };
}

// Match priority: flight number and date, then airport codes and date, then names and date.
// Legs that miss those tiers can target other flights on the same plan-zone date.
function matchNoticeLegs(legs, activities, zone) {
  const candidates = flightCandidates(activities);
  const used = new Set();
  const matches = [];
  let pending = (Array.isArray(legs) ? legs : []).filter(Boolean);
  const tiers = [
    (leg, row) => Boolean(leg.flightNumber && leg.date)
      && leg.flightNumber === row.flightNumber && leg.date === row.date,
    (leg, row) => Boolean(leg.originCode && leg.destinationCode && leg.date)
      && leg.originCode === row.originCode
      && leg.destinationCode === row.destinationCode
      && leg.date === row.date,
    (leg, row) => Boolean(leg.origin && leg.destination && leg.date)
      && sameText(leg.origin, row.origin)
      && sameText(leg.destination, row.destination)
      && leg.date === row.date,
  ];
  for (const tier of tiers) {
    const still = [];
    for (const leg of pending) {
      const hit = matches.length >= NOTICE_LIMIT
        ? null
        : takeMatch(candidates, used, (row) => tier(leg, row));
      if (!hit) {
        still.push(leg);
        continue;
      }
      used.add(hit.id);
      const update = proposalFromMatch(hit, leg);
      if (update) matches.push(update);
    }
    pending = still;
  }
  const dateOptions = [];
  const unmatched = [];
  for (const leg of pending) {
    const choices = leg.date
      ? dateCandidates(activities, used, leg.date, zone)
      : [];
    if (choices.length && dateOptions.length < NOTICE_LIMIT) {
      dateOptions.push(dateOptionFromLeg(leg, choices));
      continue;
    }
    const item = unmatchedFromLeg(leg);
    if (!item) continue;
    unmatched.push(item);
    if (unmatched.length >= NOTICE_LIMIT) break;
  }
  return { matches, unmatched, dateOptions };
}

async function askNoticeModel(prompt, key, context) {
  try {
    const response = await postXai({
      endpoint: XAI_ENDPOINT,
      body: {
        model: XAI_MODEL,
        input: prompt,
        temperature: 0,
        reasoning: { effort: 'low' },
        text: {
          format: {
            type: 'json_schema',
            name: 'airline_notice_legs',
            strict: true,
            schema: LEG_SCHEMA,
          },
        },
      },
      headers: {
        Authorization: `Bearer ${key}`,
        'Content-Type': 'application/json',
      },
      timeout: EXTRACT_TIMEOUT,
      validateStatus: () => true,
      userId: context && context.userId,
      planId: context && context.planId,
      function: 'AIRLINE_NOTICE',
    });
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

  const asked = await askNoticeModel(extractPrompt(text), modelKey, { userId, planId });
  if (asked.timeout) {
    await noteAttempt(usage, {
      data: asked.data,
      success: false,
      error: 'timeout',
      secret: modelKey,
    });
    return { status: 200, body: { error: 'timeout' } };
  }
  const legs = asked.ok ? legsFromModel(asked.parsed) : null;
  if (!legs || !legs.length) {
    await noteAttempt(usage, {
      data: asked.data,
      success: false,
      error: legs ? 'no_fields' : (asked.error || 'invalid model response'),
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
  const flights = await loadFlights(planId);
  const built = matchNoticeLegs(legs, flights, plan && plan.timeZone);
  const dateOptions = built.dateOptions || [];
  if (!built.matches.length && !dateOptions.length) {
    return {
      status: 200,
      body: {
        message: NO_MATCH,
        updates: [],
        unmatched: built.unmatched,
        dateOptions,
      },
    };
  }
  return {
    status: 200,
    body: { updates: built.matches, unmatched: built.unmatched, dateOptions },
  };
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
  matchNoticeLegs,
  XAI_ENDPOINT,
  XAI_MODEL,
};
