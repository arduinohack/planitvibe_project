const { DateTime, IANAZone } = require('luxon');
const axios = require('axios');
const { postXai } = require('./xai');
const { googleMapsKey } = require('./placeMap');
const { Event } = require('../models/Event');
const { apiKeyFromClient } = require('./xaiConfirmation');
const { logModelAttempt, recordAiUsage } = require('./aiUsage');
const {
  INSUFFICIENT_MESSAGE,
  usesServerKey,
  getBalance,
  deduct,
} = require('./aiCredits');
const { ACTIVITY_TYPES } = require('./activityTypeFields');
const { placementStart } = require('./activityChain');
const { createActivity } = require('../routes/events');
const { compareStoredOrder } = require('./activityTimes');
const { enrichPlanDayActivities } = require('./planDayEnrich');

const XAI_ENDPOINT = 'https://api.x.ai/v1/responses';
const XAI_MODEL = 'grok-4.7';
const PLAN_DAY_CREDIT_COST = 1;
const PLAN_DAY_TIMEOUT = 90000;
const PLAN_DAY_CLIENT_MARGIN_MS = 2000;
const PLAN_DAY_ENRICH_MIN_MS = 400;
const NOT_CONFIGURED = 'AI is not configured';
const UNREADABLE = 'Could not plan this day';
const TIMED_OUT = 'Plan a day timed out. You can try again or adjust the description.';
const NO_ACTIVITIES = 'No usable activities were proposed';
const UNREADABLE_RESPONSE = 'The model response could not be read';
const MAX_ACTIVITIES = 16;
const DESCRIPTION_MAX = 2000;

const TYPE_ALIASES = {
  dinner: 'dining',
  lunch: 'dining',
  breakfast: 'dining',
  brunch: 'dining',
  restaurant: 'dining',
  meal: 'dining',
  museum: 'attraction',
  sightseeing: 'attraction',
  walk: 'walking_or_cycling',
  walking: 'walking_or_cycling',
  train_ferry: 'train',
  trainferry: 'train',
  hotel: 'lodging',
};

const ALLOWED_TYPES = new Set([...ACTIVITY_TYPES, 'activity']);

const ACTIVITY_ITEM_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['type', 'name', 'location', 'durationMinutes', 'startTime', 'endTime'],
  properties: {
    type: { type: 'string' },
    name: { type: 'string' },
    location: { type: 'string' },
    durationMinutes: { type: 'integer' },
    startTime: { type: 'string' },
    endTime: { type: 'string' },
  },
};

const PLAN_DAY_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['activities'],
  properties: {
    activities: {
      type: 'array',
      items: ACTIVITY_ITEM_SCHEMA,
    },
  },
};

const PLAN_DAY_REFINE_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['activities', 'startTime'],
  properties: {
    activities: {
      type: 'array',
      items: ACTIVITY_ITEM_SCHEMA,
    },
    startTime: { type: 'string' },
  },
};

function clip(value, max) {
  const text = String(value ?? '').replace(/\s+/g, ' ').trim();
  if (!text) return '';
  if (text.length <= max) return text;
  return text.slice(0, max).trim();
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

function storedType(value) {
  const raw = clip(value, 40).toLowerCase();
  if (!raw) return 'activity';
  const aliased = TYPE_ALIASES[raw] || raw;
  if (ALLOWED_TYPES.has(aliased)) return aliased;
  return 'activity';
}

function durationMinutes(value) {
  const number = typeof value === 'number' ? value : Number(value);
  if (!Number.isInteger(number) || number < 0) return null;
  return number;
}

function parseInstant(value) {
  if (value == null || value === '') return null;
  const date = value instanceof Date ? value : new Date(value);
  if (Number.isNaN(date.getTime())) return null;
  return date;
}

function instantText(value) {
  const date = parseInstant(value);
  return date ? date.toISOString() : '';
}

function minutesBetween(start, end) {
  if (!start || !end) return null;
  const minutes = Math.round((end.getTime() - start.getTime()) / 60000);
  if (!Number.isInteger(minutes) || minutes < 0) return null;
  return minutes;
}

function proposedDuration(row) {
  const minutes = durationMinutes(row && row.durationMinutes);
  if (minutes != null) return minutes;
  return minutesBetween(parseInstant(row && row.startTime), parseInstant(row && row.endTime));
}

function proposedActivities(raw) {
  const rows = raw && Array.isArray(raw.activities) ? raw.activities : [];
  const activities = [];
  for (const row of rows) {
    if (!row || typeof row !== 'object' || Array.isArray(row)) continue;
    const name = clip(row.name, 120);
    const minutes = proposedDuration(row);
    if (!name || minutes == null) continue;
    const start = parseInstant(row.startTime);
    const end = parseInstant(row.endTime);
    activities.push({
      type: storedType(row.type),
      name,
      location: clip(row.location, 200),
      durationMinutes: minutes,
      startTime: start ? start.toISOString() : null,
      endTime: end
        ? end.toISOString()
        : (start ? new Date(start.getTime() + minutes * 60000).toISOString() : null),
    });
    if (activities.length >= MAX_ACTIVITIES) break;
  }
  return activities;
}

// Review times follow the insert chain: the first start, then each later
// activity at the previous end. Duration stays as proposed.
function scheduleProposedActivities(activities, start) {
  const rows = Array.isArray(activities) ? activities : [];
  const firstStart = parseInstant(rows[0] && rows[0].startTime);
  let cursor = firstStart || parseInstant(start);
  if (!cursor) {
    return rows.map((activity) => ({ ...activity }));
  }
  return rows.map((activity) => {
    const startTime = cursor.toISOString();
    const end = new Date(cursor.getTime() + activity.durationMinutes * 60000);
    cursor = end;
    return {
      type: activity.type,
      name: activity.name,
      location: activity.location,
      durationMinutes: activity.durationMinutes,
      startTime,
      endTime: end.toISOString(),
    };
  });
}

function proposalStart(activities, fallback) {
  const first = parseInstant(activities && activities[0] && activities[0].startTime);
  if (first) return first.toISOString();
  return fallback || null;
}

function planDateText(value) {
  const date = parseInstant(value);
  return date ? date.toISOString() : '';
}

const MONTHS = {
  jan: 1, january: 1,
  feb: 2, february: 2,
  mar: 3, march: 3,
  apr: 4, april: 4,
  may: 5,
  jun: 6, june: 6,
  jul: 7, july: 7,
  aug: 8, august: 8,
  sep: 9, sept: 9, september: 9,
  oct: 10, october: 10,
  nov: 11, november: 11,
  dec: 12, december: 12,
};

const MONTH_NAME = 'jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?';
const WEEKDAY = 'sun(?:day)?|mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?';
const DAY_TRIP_HOUR = 9;
const DAY_TRIP_MINUTE = 0;
const DAY_OPEN_HOUR = 6;
const DAY_OPEN_MINUTE = 0;
const DAY_CLOSE_HOUR = 19;
const DAY_CLOSE_MINUTE = 0;
const DAY_SWEET_START_HOUR = 9;
const DAY_SWEET_START_MINUTE = 0;
const DAY_SWEET_END_HOUR = 17;
const DAY_SWEET_END_MINUTE = 0;
const GEOCODE_URL = 'https://maps.googleapis.com/maps/api/geocode/json';
const TIMEZONE_URL = 'https://maps.googleapis.com/maps/api/timezone/json';

function zoneName(timeZone) {
  const zone = typeof timeZone === 'string' ? timeZone.trim() : '';
  if (!zone) return 'UTC';
  const check = DateTime.now().setZone(zone);
  return check.isValid ? zone : 'UTC';
}

function fullYear(value) {
  const text = String(value || '');
  const number = Number(text);
  if (!Number.isInteger(number)) return null;
  if (text.length <= 2) return 2000 + number;
  return number;
}

function monthNumber(name) {
  const key = String(name || '').toLowerCase().replace(/\./g, '');
  return MONTHS[key] || null;
}

function calendarDay(year, month, day) {
  if (!year || !month || !day) return null;
  const date = DateTime.utc(year, month, day);
  if (!date.isValid || date.year !== year || date.month !== month || date.day !== day) {
    return null;
  }
  return { year, month, day };
}

function localDay(value, timeZone) {
  const date = parseInstant(value);
  if (!date) return null;
  const local = DateTime.fromJSDate(date, { zone: zoneName(timeZone) });
  if (!local.isValid) return null;
  return { year: local.year, month: local.month, day: local.day };
}

function uniqueMonthYear(days) {
  const rows = (days || []).filter(Boolean);
  if (!rows.length) return null;
  const first = rows[0];
  if (rows.every((row) => row.year === first.year && row.month === first.month)) {
    return { year: first.year, month: first.month };
  }
  return null;
}

function textMonthYear(text) {
  const source = String(text || '');
  const monthMatch = source.match(new RegExp(`\\b(${MONTH_NAME})\\b`, 'i'));
  const yearMatch = source.match(/\b(20\d{2})\b/);
  const month = monthMatch ? monthNumber(monthMatch[1]) : null;
  const year = yearMatch ? Number(yearMatch[1]) : null;
  if (month && year) return { month, year };
  if (month) return { month, year: null };
  return null;
}

function planMonthYear(plan) {
  const zone = plan && (plan.dayZone || plan.timeZone);
  const start = localDay(plan && plan.startDate, zone);
  const end = localDay(plan && plan.endDate, zone);
  if (start && end && start.year === end.year && start.month === end.month) {
    return { year: start.year, month: start.month };
  }
  if (start && !end) return { year: start.year, month: start.month };
  return start ? { year: start.year, month: null } : null;
}

function activityMonthYear(activities, timeZone) {
  return uniqueMonthYear((activities || []).map((activity) => (
    localDay(activity && (activity.startTime || activity.endTime), timeZone)
  )));
}

function firstDateMatch(text) {
  const source = String(text || '');
  const patterns = [
    new RegExp(`\\b(?:(?:${WEEKDAY})\\s+)?(\\d{4})-(\\d{2})-(\\d{2})\\b`, 'i'),
    new RegExp(`\\b(?:(?:${WEEKDAY})\\s+)?(\\d{1,2})[-\\s](${MONTH_NAME})\\.?[-\\s,]+(\\d{2}|\\d{4})\\b`, 'i'),
    new RegExp(`\\b(?:(?:${WEEKDAY})\\s+)?(\\d{1,2})(?:st|nd|rd|th)?\\s+(${MONTH_NAME})\\.?\\s+(\\d{2}|\\d{4})\\b`, 'i'),
    new RegExp(`\\b(?:(?:${WEEKDAY})\\s+)?(${MONTH_NAME})\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?,?\\s+(\\d{2}|\\d{4})\\b`, 'i'),
  ];
  let best = null;
  patterns.forEach((pattern, index) => {
    const match = pattern.exec(source);
    if (!match) return;
    if (best && match.index > best.index) return;
    if (best && match.index === best.index && index > best.index) return;
    let year;
    let month;
    let day;
    if (index === 0) {
      year = Number(match[1]);
      month = Number(match[2]);
      day = Number(match[3]);
    } else if (index === 3) {
      month = monthNumber(match[1]);
      day = Number(match[2]);
      year = fullYear(match[3]);
    } else {
      day = Number(match[1]);
      month = monthNumber(match[2]);
      year = fullYear(match[3]);
    }
    const date = calendarDay(year, month, day);
    if (!date) return;
    best = { index: match.index, date };
  });
  return best ? best.date : null;
}

function ordinalDay(text) {
  const match = String(text || '').match(/\b(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)\b/i);
  if (!match) return null;
  const day = Number(match[1]);
  if (!Number.isInteger(day) || day < 1 || day > 31) return null;
  return day;
}

function extractExplicitDate(text, plan, activities, zone) {
  const named = firstDateMatch(text);
  if (named) return named;
  const day = ordinalDay(text);
  if (!day) return null;
  const useZone = zone || dayZone(plan, text, activities);
  const fromText = textMonthYear(text);
  const fromPlan = planMonthYear({ ...(plan || {}), dayZone: useZone });
  const fromActivities = activityMonthYear(activities, useZone);
  const month = (fromText && fromText.month)
    || (fromPlan && fromPlan.month)
    || (fromActivities && fromActivities.month)
    || null;
  const year = (fromText && fromText.year)
    || (fromPlan && fromPlan.year)
    || (fromActivities && fromActivities.year)
    || null;
  return calendarDay(year, month, day);
}

function extractClockTime(text) {
  const source = String(text || '');
  const ampm = source.match(/\b(\d{1,2})(?::([0-5]\d))?\s*(am|pm)\b/i);
  if (ampm) {
    let hour = Number(ampm[1]);
    const minute = ampm[2] ? Number(ampm[2]) : 0;
    const period = ampm[3].toLowerCase();
    if (hour < 1 || hour > 12) return null;
    if (period === 'am') hour = hour === 12 ? 0 : hour;
    else hour = hour === 12 ? 12 : hour + 12;
    return { hour, minute };
  }
  const clock = source.match(/\b([01]?\d|2[0-3]):([0-5]\d)\b/);
  if (clock) return { hour: Number(clock[1]), minute: Number(clock[2]) };
  return null;
}

function extractTimeOfDay(text) {
  const clock = extractClockTime(text);
  if (clock) return clock;
  const source = String(text || '');
  if (/\bafternoon\b/i.test(source)) return { hour: 13, minute: 0 };
  if (/\bevening\b/i.test(source)) return { hour: 18, minute: 0 };
  if (/\bnight\b/i.test(source)) return { hour: 20, minute: 0 };
  if (/\bmorning\b/i.test(source)) return { hour: DAY_TRIP_HOUR, minute: DAY_TRIP_MINUTE };
  return null;
}

const PLACE_ALIASES = [
  { pattern: /\b(nyc|new york city)\b/i, zone: 'America/New_York' },
  { pattern: /\blos angeles\b/i, zone: 'America/Los_Angeles' },
  { pattern: /\b(wellington|christchurch)\b/i, zone: 'Pacific/Auckland' },
  { pattern: /\b(kolkata|calcutta|mumbai|bombay|delhi|new delhi|chennai|madras|bengaluru|bangalore)\b/i, zone: 'Asia/Calcutta' },
  { pattern: /\b(ho chi minh|saigon)\b/i, zone: 'Asia/Saigon' },
  { pattern: /\b(kathmandu|katmandu)\b/i, zone: 'Asia/Katmandu' },
  { pattern: /\bmontreal\b/i, zone: 'America/Toronto' },
  { pattern: /\bbarcelona\b/i, zone: 'Europe/Madrid' },
  { pattern: /\bcape town\b/i, zone: 'Africa/Johannesburg' },
  { pattern: /\b(edinburgh|glasgow|manchester)\b/i, zone: 'Europe/London' },
];

let ianaCityIndex = null;

function placeText(text) {
  return ` ${String(text || '').toLowerCase().replace(/[_/,]+/g, ' ').replace(/[^a-z0-9\s]/g, ' ').replace(/\s+/g, ' ').trim()} `;
}

function ianaCities() {
  if (ianaCityIndex) return ianaCityIndex;
  const zones = typeof Intl.supportedValuesOf === 'function'
    ? Intl.supportedValuesOf('timeZone')
    : [];
  const rows = [];
  for (const zone of zones) {
    if (!IANAZone.isValidZone(zone)) continue;
    const city = zone.split('/').pop().replace(/_/g, ' ').trim();
    if (!city || city.length < 4 || city.toUpperCase() === 'UTC') continue;
    rows.push({ city: city.toLowerCase(), zone });
  }
  rows.sort((left, right) => right.city.length - left.city.length || left.zone.localeCompare(right.zone));
  ianaCityIndex = rows;
  return rows;
}

function inferPlaceZone(text) {
  const source = String(text || '');
  if (!source.trim()) return '';
  const padded = placeText(source);
  const zones = typeof Intl.supportedValuesOf === 'function'
    ? Intl.supportedValuesOf('timeZone')
    : [];
  for (const zone of zones) {
    if (source.includes(zone)) return zone;
  }
  for (const row of PLACE_ALIASES) {
    if (row.pattern.test(source) && IANAZone.isValidZone(row.zone)) return row.zone;
  }
  for (const row of ianaCities()) {
    if (padded.includes(` ${row.city} `)) return row.zone;
  }
  return '';
}

function activityPlaceText(activities) {
  return (activities || [])
    .map((activity) => `${activity && activity.location || ''} ${activity && activity.name || ''}`)
    .join(' ');
}

function inferredDayZone(plan, text, activities) {
  return inferPlaceZone(text)
    || inferPlaceZone(plan && plan.destination)
    || inferPlaceZone(activityPlaceText(activities));
}

// A day trip uses the destination day, even when the plan zone is UTC.
function dayZone(plan, text, activities) {
  return inferredDayZone(plan, text, activities) || zoneName(plan && plan.timeZone);
}

async function lookupPlaceZone(query, when) {
  const key = googleMapsKey();
  const address = clip(query, 120);
  if (!key || !address) return '';
  try {
    const geo = await axios.get(GEOCODE_URL, {
      params: { address, key },
      timeout: 8000,
      validateStatus: () => true,
    });
    const location = geo && geo.data && Array.isArray(geo.data.results)
      && geo.data.results[0] && geo.data.results[0].geometry
      && geo.data.results[0].geometry.location;
    if (!location || location.lat == null || location.lng == null) return '';
    const stamp = when instanceof Date && !Number.isNaN(when.getTime()) ? when : new Date();
    const zoneRes = await axios.get(TIMEZONE_URL, {
      params: {
        location: `${location.lat},${location.lng}`,
        timestamp: Math.floor(stamp.getTime() / 1000),
        key,
      },
      timeout: 8000,
      validateStatus: () => true,
    });
    const zone = zoneRes && zoneRes.data && typeof zoneRes.data.timeZoneId === 'string'
      ? zoneRes.data.timeZoneId.trim()
      : '';
    return zone && IANAZone.isValidZone(zone) ? zone : '';
  } catch (_) {
    return '';
  }
}

async function resolveDayZone(plan, text, activities) {
  const inferred = inferredDayZone(plan, text, activities);
  if (inferred) return inferred;
  const date = extractExplicitDate(text, plan, activities);
  const when = date
    ? DateTime.utc(date.year, date.month, date.day, 12).toJSDate()
    : new Date();
  const query = clip(plan && plan.destination, 120) || clip(text, 120);
  const lookedUp = await lookupPlaceZone(query, when);
  return lookedUp || zoneName(plan && plan.timeZone);
}

function namedDayStart(text, plan, activities, zone) {
  const useZone = zone || dayZone(plan, text, activities);
  const date = extractExplicitDate(text, plan, activities, useZone);
  if (!date) return null;
  const clock = extractTimeOfDay(text) || { hour: DAY_TRIP_HOUR, minute: DAY_TRIP_MINUTE };
  const local = DateTime.fromObject({
    year: date.year,
    month: date.month,
    day: date.day,
    hour: clock.hour,
    minute: clock.minute,
    second: 0,
    millisecond: 0,
  }, { zone: useZone });
  if (!local.isValid) return null;
  return local.toUTC().toJSDate().toISOString();
}

function localClock(date, hour, minute, zone) {
  return DateTime.fromObject({
    year: date.year,
    month: date.month,
    day: date.day,
    hour,
    minute,
    second: 0,
    millisecond: 0,
  }, { zone });
}

// Keep a named local day inside 6:00-19:00, preferring 9:00-17:00, unless the text names a clock.
// If the sequence is longer than 6:00-19:00, stretch both sides of those bounds and stay on the
// named calendar day when it can still start at or after midnight.
function fitNamedDay(activities, namedStart, zone, text) {
  const rows = Array.isArray(activities) ? activities : [];
  if (!namedStart || !rows.length) return rows;
  if (extractClockTime(text)) return rows;
  const start = DateTime.fromISO(namedStart, { zone: 'utc' }).setZone(zoneName(zone));
  if (!start.isValid) return rows;
  const total = rows.reduce((sum, row) => sum + (Number(row.durationMinutes) || 0), 0);
  const day = { year: start.year, month: start.month, day: start.day };
  const zoneId = zoneName(zone);
  const close = localClock(day, DAY_CLOSE_HOUR, DAY_CLOSE_MINUTE, zoneId);
  const open = localClock(day, DAY_OPEN_HOUR, DAY_OPEN_MINUTE, zoneId);
  const sweetStart = localClock(day, DAY_SWEET_START_HOUR, DAY_SWEET_START_MINUTE, zoneId);
  const midnight = localClock(day, 0, 0, zoneId);
  if (!close.isValid || !open.isValid || !sweetStart.isValid || !midnight.isValid) return rows;
  let next = sweetStart;
  if (next.plus({ minutes: total }) > close) {
    next = close.minus({ minutes: total });
    if (next < open) {
      const windowMinutes = close.diff(open, 'minutes').minutes;
      const overflow = Math.max(0, total - windowMinutes);
      next = open.minus({ minutes: Math.floor(overflow / 2) });
      if (next < midnight) next = midnight;
    }
  }
  if (next.equals(start)) return rows;
  return scheduleProposedActivities(
    rows.map((row) => ({ ...row, startTime: null, endTime: null })),
    next.toUTC().toISO(),
  );
}

function applyNamedDayStart(activities, startIso) {
  if (!startIso || !Array.isArray(activities) || !activities.length) return activities;
  return activities.map((activity, index) => (
    index === 0 ? { ...activity, startTime: startIso } : activity
  ));
}

function existingActivityLine(activity) {
  return [
    clip(activity.name, 80),
    clip(activity.type, 40),
    clip(activity.location, 80),
    instantText(activity.startTime) || '(no start)',
    instantText(activity.endTime) || '(no end)',
  ].join(' | ');
}

function proposedActivityLine(activity) {
  return [
    clip(activity.type, 40),
    clip(activity.name, 80),
    clip(activity.location, 80),
    String(activity.durationMinutes),
    instantText(activity.startTime) || '(no start)',
    instantText(activity.endTime) || '(no end)',
  ].join(' | ');
}

function planDayPrompt(plan, activities, description, zone) {
  const dayTimeZone = zone || dayZone(plan, description, activities);
  const lines = [
    'You propose one day of activities. Return JSON only.',
    'activities is the sequence in visit order.',
    'Each item has type, name, location, durationMinutes, startTime, and endTime.',
    `type is one of: activity, ${ACTIVITY_TYPES.join(', ')}.`,
    'durationMinutes is a whole number of minutes.',
    'startTime and endTime are ISO-8601 instants.',
    'endTime is startTime plus durationMinutes.',
    'Extract and use any explicit calendar date in the description.',
    'Sunday 16-Jan-28, 16-Jan-28, 16 January 2028, and the 16th when the month and year are clear all count as dates.',
    'Write those instants for the day time zone.',
    'The day time zone is the local zone of the city or place for this day, including daylight saving.',
    'Keep the sequence on that calendar day in the day time zone, even when the plan time zone is different.',
    'A day trip can start as early as 6:00 local time and should return around or before 19:00 local time.',
    'After 9:00 and before 17:00 local time is the sweet spot for a day trip.',
    'Prefer the main activities after 9:00 and before 17:00. Use 6:00 to 9:00 or 17:00 to 19:00 only when needed for travel or a longer day.',
    'Use straightforward commute times and reasonable visit times for attractions.',
    'If the requested day cannot fit between 6:00 and 19:00 local time, still propose the full sequence. Start before 6:00 and return after 19:00, stretching both sides of those bounds. Keep that stretched day on the calendar day when it can still start at or after midnight. The user can tweak the itinerary.',
    'When the description names a date, the first activity starts on that date at 9:00, unless the description names a different time, the sequence needs an earlier start to return by 19:00, or the sequence is too long for 6:00 to 19:00 and must start before 6:00.',
    'When no date is named, the first start should follow the last existing activity when one is present.',
    'Each later start should be the previous end.',
    'location is place text. Do not invent a Google Place ID.',
    'Include travel the description asks for, such as train or walking.',
    'Do not change or repeat activities that are already on the plan unless the description asks to go there.',
    '',
    `Plan: ${clip(plan && plan.name, 120)}`,
    `Destination: ${clip(plan && plan.destination, 120)}`,
    `Plan time zone: ${clip(plan && plan.timeZone, 80)}`,
    `Day time zone: ${clip(dayTimeZone, 80)}`,
    `Plan start: ${planDateText(plan && plan.startDate) || '(none)'}`,
    `Plan end: ${planDateText(plan && plan.endDate) || '(none)'}`,
    'Existing activities (name | type | location | startTime | endTime):',
  ];
  const rows = (activities || []).slice(0, 80).map(existingActivityLine);
  if (!rows.length) lines.push('(none)');
  else lines.push(...rows);
  lines.push('', `Description: ${description}`);
  return lines.join('\n');
}

function planDayRefinePrompt(plan, existing, proposed, instruction, startTime, zone) {
  const dayTimeZone = zone || dayZone(plan, instruction, [...(existing || []), ...(proposed || [])]);
  const lines = [
    'You update a proposed day of activities. Return JSON only.',
    'activities is the updated sequence in visit order.',
    'Each item has type, name, location, durationMinutes, startTime, and endTime.',
    `type is one of: activity, ${ACTIVITY_TYPES.join(', ')}.`,
    'durationMinutes is a whole number of minutes.',
    'startTime and endTime are ISO-8601 instants.',
    'endTime is startTime plus durationMinutes.',
    'Extract and use any explicit calendar date in the instruction.',
    'Sunday 16-Jan-28, 16-Jan-28, 16 January 2028, and the 16th when the month and year are clear all count as dates.',
    'Write those instants for the day time zone.',
    'The day time zone is the local zone of the city or place for this day, including daylight saving.',
    'Keep the sequence on that calendar day in the day time zone, even when the plan time zone is different.',
    'A day trip can start as early as 6:00 local time and should return around or before 19:00 local time.',
    'After 9:00 and before 17:00 local time is the sweet spot for a day trip.',
    'Prefer the main activities after 9:00 and before 17:00. Use 6:00 to 9:00 or 17:00 to 19:00 only when needed for travel or a longer day.',
    'Use straightforward commute times and reasonable visit times for attractions.',
    'If the requested day cannot fit between 6:00 and 19:00 local time, still propose the full sequence. Start before 6:00 and return after 19:00, stretching both sides of those bounds. Keep that stretched day on the calendar day when it can still start at or after midnight. The user can tweak the itinerary.',
    'When the instruction names a date, the first activity starts on that date at 9:00, unless the instruction names a different time, the sequence needs an earlier start to return by 19:00, or the sequence is too long for 6:00 to 19:00 and must start before 6:00.',
    'Each later start should be the previous end.',
    'location is place text. Do not invent a Google Place ID.',
    'Apply the instruction to the current proposed list.',
    'startTime is the ISO-8601 start of the first activity.',
    'If the instruction changes the start, set startTime to the new start. Otherwise repeat the current start.',
    'Do not change or repeat activities that are already on the plan unless the instruction asks to go there.',
    '',
    `Plan: ${clip(plan && plan.name, 120)}`,
    `Destination: ${clip(plan && plan.destination, 120)}`,
    `Plan time zone: ${clip(plan && plan.timeZone, 80)}`,
    `Day time zone: ${clip(dayTimeZone, 80)}`,
    `Plan start: ${planDateText(plan && plan.startDate) || '(none)'}`,
    `Plan end: ${planDateText(plan && plan.endDate) || '(none)'}`,
    'Existing activities (name | type | location | startTime | endTime):',
  ];
  const stored = (existing || []).slice(0, 80).map(existingActivityLine);
  if (!stored.length) lines.push('(none)');
  else lines.push(...stored);
  lines.push('', 'Current proposed activities (type | name | location | durationMinutes | startTime | endTime):');
  const current = (proposed || []).map(proposedActivityLine);
  if (!current.length) lines.push('(none)');
  else lines.push(...current);
  lines.push('', `Current start: ${clip(startTime, 40) || '(none)'}`);
  lines.push('', `Instruction: ${instruction}`);
  return lines.join('\n');
}

async function askPlanDayModel(prompt, apiKey, context, schema, schemaName) {
  const key = typeof apiKey === 'string' ? apiKey.trim() : '';
  if (!key) return { ok: false, error: NOT_CONFIGURED };
  try {
    const response = await postXai({
      endpoint: XAI_ENDPOINT,
      body: {
        model: XAI_MODEL,
        input: prompt,
        text: {
          format: {
            type: 'json_schema',
            name: schemaName || 'plan_day',
            strict: true,
            schema: schema || PLAN_DAY_SCHEMA,
          },
        },
      },
      headers: {
        Authorization: `Bearer ${key}`,
        'Content-Type': 'application/json',
      },
      timeout: PLAN_DAY_TIMEOUT,
      validateStatus: () => true,
      userId: context && context.userId,
      planId: context && context.planId,
      function: 'PLAN_DAY',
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
    const message = error && error.message ? error.message : 'request failed';
    const timeout = (error && error.code === 'ECONNABORTED')
      || String(message).toLowerCase().includes('timeout');
    return {
      ok: false,
      timeout,
      data: error && error.response && error.response.data,
      error: timeout ? TIMED_OUT : message,
    };
  }
}

function failedPlanDay(asked) {
  if (asked && asked.timeout) return { status: 504, message: TIMED_OUT };
  if (asked && asked.ok) return { status: 502, message: NO_ACTIVITIES };
  const detail = clip(asked && asked.error, 160);
  if (detail === 'invalid model response') {
    return { status: 502, message: UNREADABLE_RESPONSE };
  }
  if (/^status \d+$/.test(detail)) {
    return { status: 502, message: `The AI service returned ${detail}` };
  }
  if (detail && detail !== UNREADABLE) {
    return { status: 502, message: detail };
  }
  return { status: 502, message: UNREADABLE };
}

async function noteInsufficient(userId, planId) {
  await recordAiUsage({
    userId,
    planId,
    feature: 'planDay',
    provider: 'server',
    usedUserKey: false,
    success: false,
    error: INSUFFICIENT_MESSAGE,
  });
}

async function defaultPlanDayStart(planId) {
  const start = await placementStart(planId);
  return start ? start.toISOString() : null;
}

function enrichBudgetMs(startedAt) {
  const remaining = PLAN_DAY_TIMEOUT - (Date.now() - startedAt) - PLAN_DAY_CLIENT_MARGIN_MS;
  if (remaining < PLAN_DAY_ENRICH_MIN_MS) return 0;
  return Math.min(remaining, 10000);
}

// Propose does not write activities. The balance is checked before a server-key
// model call, and 1 credit is deducted after a usable proposal. A user key
// costs nothing for that call.
async function proposePlanDay({ plan, description, aiClient, userId }) {
  const startedAt = Date.now();
  const planId = String(plan && plan._id || '');
  const usage = {
    userId: String(userId || ''),
    planId,
    feature: 'planDay',
    aiClient,
  };
  const modelKey = apiKeyFromClient(aiClient);
  if (!modelKey) return { status: 503, message: NOT_CONFIGURED };

  const serverCharge = usesServerKey(aiClient);
  if (serverCharge) {
    const balance = await getBalance(userId);
    if (balance < PLAN_DAY_CREDIT_COST) {
      await noteInsufficient(userId, planId);
      return { status: 402, message: INSUFFICIENT_MESSAGE };
    }
  }

  const existing = await Event.find({ planId })
    .select('name type location startTime endTime eventNum')
    .lean();
  existing.sort(compareStoredOrder);

  const zone = await resolveDayZone(plan, description, existing);
  const asked = await askPlanDayModel(
    planDayPrompt(plan, existing, description, zone),
    modelKey,
    { userId, planId },
  );
  const parsed = asked.ok ? proposedActivities(asked.parsed) : [];
  const namedStart = namedDayStart(description, plan, existing, zone);
  const fallbackStart = namedStart || await defaultPlanDayStart(planId);
  const scheduled = scheduleProposedActivities(
    namedStart ? applyNamedDayStart(parsed, namedStart) : parsed,
    fallbackStart,
  );
  const scheduledDay = namedStart ? fitNamedDay(scheduled, namedStart, zone, description) : scheduled;
  let activities = scheduledDay;
  const proposeBudget = enrichBudgetMs(startedAt);
  if (proposeBudget) {
    try {
      activities = await enrichPlanDayActivities(scheduledDay, {
        zone,
        destination: plan && plan.destination,
        budgetMs: proposeBudget,
      });
    } catch (_) {
      activities = scheduledDay;
    }
  }
  if (!activities.length) {
    await logModelAttempt(usage, {
      aiClient,
      data: asked.data,
      fallbackModel: XAI_MODEL,
      success: false,
      error: asked.error || UNREADABLE,
      secret: modelKey,
    });
    return failedPlanDay(asked);
  }

  if (serverCharge) {
    const paid = await deduct(userId, PLAN_DAY_CREDIT_COST);
    if (!paid.ok) {
      await noteInsufficient(userId, planId);
      return { status: 402, message: INSUFFICIENT_MESSAGE };
    }
  }

  await logModelAttempt(usage, {
    aiClient,
    data: asked.data,
    fallbackModel: XAI_MODEL,
    success: true,
    secret: modelKey,
  });
  return {
    status: 200,
    activities,
    defaultStart: proposalStart(activities, fallbackStart),
    timeZone: zone,
  };
}

function refinedStart(modelStart, requestedStart, fallbackStart) {
  const fromModel = parseStart(modelStart);
  if (fromModel.date) return fromModel.date.toISOString();
  const fromRequest = parseStart(requestedStart);
  if (fromRequest.date) return fromRequest.date.toISOString();
  return fallbackStart;
}

// Refine does not write activities. It sends the current proposed list and one
// instruction, then returns a replacement list. A successful server-key call
// deducts 1 credit. A failed call costs nothing.
async function refinePlanDay({ plan, instruction, activities, startTime, aiClient, userId }) {
  const startedAt = Date.now();
  const planId = String(plan && plan._id || '');
  const usage = {
    userId: String(userId || ''),
    planId,
    feature: 'planDay',
    aiClient,
  };
  const reviewed = reviewedActivities(activities);
  if (reviewed.error) return { status: 400, message: reviewed.error };

  const modelKey = apiKeyFromClient(aiClient);
  if (!modelKey) return { status: 503, message: NOT_CONFIGURED };

  const serverCharge = usesServerKey(aiClient);
  if (serverCharge) {
    const balance = await getBalance(userId);
    if (balance < PLAN_DAY_CREDIT_COST) {
      await noteInsufficient(userId, planId);
      return { status: 402, message: INSUFFICIENT_MESSAGE };
    }
  }

  const existing = await Event.find({ planId })
    .select('name type location startTime endTime eventNum')
    .lean();
  existing.sort(compareStoredOrder);

  const zone = await resolveDayZone(plan, instruction, [...existing, ...reviewed.activities]);
  const asked = await askPlanDayModel(
    planDayRefinePrompt(plan, existing, reviewed.activities, instruction, startTime, zone),
    modelKey,
    { userId, planId },
    PLAN_DAY_REFINE_SCHEMA,
    'plan_day_refine',
  );
  const parsed = asked.ok ? proposedActivities(asked.parsed) : [];
  const namedStart = namedDayStart(instruction, plan, existing, zone);
  const fallbackStart = namedStart || await defaultPlanDayStart(planId);
  const dayStart = namedStart
    || (parsed[0] && parsed[0].startTime
      ? parsed[0].startTime
      : refinedStart(asked.parsed && asked.parsed.startTime, startTime, fallbackStart));
  const scheduled = scheduleProposedActivities(
    namedStart ? applyNamedDayStart(parsed, namedStart) : parsed,
    dayStart,
  );
  const scheduledDay = namedStart ? fitNamedDay(scheduled, namedStart, zone, instruction) : scheduled;
  let next = scheduledDay;
  const refineBudget = enrichBudgetMs(startedAt);
  if (refineBudget) {
    try {
      next = await enrichPlanDayActivities(scheduledDay, {
        zone,
        destination: plan && plan.destination,
        budgetMs: refineBudget,
      });
    } catch (_) {
      next = scheduledDay;
    }
  }
  if (!next.length) {
    await logModelAttempt(usage, {
      aiClient,
      data: asked.data,
      fallbackModel: XAI_MODEL,
      success: false,
      error: asked.error || UNREADABLE,
      secret: modelKey,
    });
    return failedPlanDay(asked);
  }

  if (serverCharge) {
    const paid = await deduct(userId, PLAN_DAY_CREDIT_COST);
    if (!paid.ok) {
      await noteInsufficient(userId, planId);
      return { status: 402, message: INSUFFICIENT_MESSAGE };
    }
  }

  await logModelAttempt(usage, {
    aiClient,
    data: asked.data,
    fallbackModel: XAI_MODEL,
    success: true,
    secret: modelKey,
  });
  return {
    status: 200,
    activities: next,
    defaultStart: proposalStart(next, dayStart),
    timeZone: zone,
  };
}

function reviewedActivities(raw) {
  if (!Array.isArray(raw)) return { error: 'Activities must be a list' };
  if (!raw.length) return { error: 'Choose at least one activity' };
  if (raw.length > MAX_ACTIVITIES) return { error: 'Too many activities' };
  const activities = [];
  for (const row of raw) {
    if (!row || typeof row !== 'object' || Array.isArray(row)) {
      return { error: 'Each activity needs a name, type, and duration' };
    }
    const name = clip(row.name, 120);
    const minutes = durationMinutes(row.durationMinutes);
    const type = storedType(row.type);
    if (!name || minutes == null) {
      return { error: 'Each activity needs a name, type, and duration' };
    }
    const start = parseInstant(row.startTime);
    const end = parseInstant(row.endTime);
    activities.push({
      type,
      name,
      location: clip(row.location, 200),
      durationMinutes: minutes,
      startTime: start ? start.toISOString() : null,
      endTime: end ? end.toISOString() : null,
    });
  }
  return { activities };
}

function parseStart(value) {
  if (value == null || value === '') return { empty: true };
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return { invalid: true };
  return { date };
}

// Insert writes only the accepted activities. Existing rows keep their times.
async function insertPlanDay({ planId, callerId, startTime, activities, timeZone }) {
  const reviewed = reviewedActivities(activities);
  if (reviewed.error) return { status: 400, body: { message: reviewed.error } };
  const parsedStart = parseStart(startTime);
  if (parsedStart.invalid) {
    return { status: 400, body: { message: 'Start time is not a valid date' } };
  }

  const existing = await Event.find({ planId }).select('_id eventNum').lean();
  existing.sort(compareStoredOrder);
  let insertAfter = existing.length ? String(existing[existing.length - 1]._id) : '';
  let cursor = parsedStart.date || await placementStart(planId);
  if (!cursor) {
    return { status: 400, body: { message: 'Start time is required' } };
  }

  const created = [];
  for (const activity of reviewed.activities) {
    const body = {
      planId,
      name: activity.name,
      type: activity.type,
      location: activity.location,
      startTime: cursor.toISOString(),
      durationMinutes: activity.durationMinutes,
    };
    const zone = zoneName(timeZone);
    if (typeof timeZone === 'string' && timeZone.trim() && zone === timeZone.trim()) {
      body.timeZone = zone;
    }
    if (insertAfter) body.insertAfter = insertAfter;
    const result = await createActivity(callerId, body);
    if (!result || result.status !== 201 || !result.body || !result.body._id) {
      return {
        status: result && result.status ? result.status : 500,
        body: {
          message: (result && result.body && result.body.message) || 'Could not insert the day',
          created,
        },
      };
    }
    created.push(result.body);
    insertAfter = String(result.body._id);
    const end = result.body.endTime ? new Date(result.body.endTime) : null;
    if (!end || Number.isNaN(end.getTime())) {
      return { status: 500, body: { message: 'Could not insert the day', created } };
    }
    cursor = end;
  }
  return { status: 201, body: { activities: created } };
}

module.exports = {
  XAI_ENDPOINT,
  XAI_MODEL,
  PLAN_DAY_CREDIT_COST,
  PLAN_DAY_TIMEOUT,
  DESCRIPTION_MAX,
  proposePlanDay,
  refinePlanDay,
  insertPlanDay,
  proposedActivities,
  scheduleProposedActivities,
  namedDayStart,
  extractExplicitDate,
  dayZone,
  resolveDayZone,
  fitNamedDay,
};
