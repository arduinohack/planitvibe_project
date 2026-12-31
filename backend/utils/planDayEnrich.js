const axios = require('axios');
const { DateTime } = require('luxon');
const { googleMapsKey } = require('./placeMap');

const SEARCH_URL = 'https://places.googleapis.com/v1/places:searchText';
const ROUTES_URL = 'https://routes.googleapis.com/directions/v2:computeRoutes';
const SEARCH_MASK = [
  'places.id',
  'places.displayName',
  'places.regularOpeningHours',
  'places.currentOpeningHours',
].join(',');
const ROUTES_MASK = [
  'routes.duration',
  'routes.legs.steps.transitDetails.stopDetails.departureTime',
  'routes.legs.steps.transitDetails.stopDetails.arrivalTime',
].join(',');
const LOOKUP_TIMEOUT_MS = 6000;
const ENRICH_BUDGET_MS = 10000;
const HOURS_TYPES = new Set(['attraction', 'tour', 'activity']);
const TRANSIT_TYPES = new Set(['train', 'public_transport', 'bus', 'ferry']);

function clip(value, max) {
  const text = String(value ?? '').replace(/\s+/g, ' ').trim();
  if (!text) return '';
  if (text.length <= max) return text;
  return text.slice(0, max).trim();
}

function normalizeName(value) {
  return clip(value, 160).toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
}

function placeName(place) {
  const display = place && place.displayName;
  if (typeof display === 'string') return display.trim();
  if (display && typeof display.text === 'string') return display.text.trim();
  return '';
}

function clearPlaceMatch(query, places) {
  const rows = Array.isArray(places) ? places.filter((place) => place && typeof place === 'object') : [];
  if (!rows.length) return null;
  const want = normalizeName(query);
  if (!want) return rows.length === 1 ? rows[0] : null;
  const exact = rows.find((place) => normalizeName(placeName(place)) === want);
  if (exact) return exact;
  const partial = rows.filter((place) => {
    const name = normalizeName(placeName(place));
    return name && (name.includes(want) || want.includes(name));
  });
  if (partial.length === 1) return partial[0];
  if (rows.length === 1) return rows[0];
  return null;
}

function periodDate(point) {
  const date = point && point.date;
  if (!date || typeof date !== 'object') return null;
  const year = Number(date.year);
  const month = Number(date.month);
  const day = Number(date.day);
  if (!Number.isInteger(year) || !Number.isInteger(month) || !Number.isInteger(day)) return null;
  return { year, month, day };
}

function sameLocalDate(left, right) {
  return left && right
    && left.year === right.year
    && left.month === right.month
    && left.day === right.day;
}

function currentHoursCover(hours, local) {
  if (!hours || typeof hours !== 'object' || !local || !local.isValid) return false;
  const periods = Array.isArray(hours.periods) ? hours.periods : [];
  const visit = { year: local.year, month: local.month, day: local.day };
  return periods.some((period) => sameLocalDate(periodDate(period && period.open), visit));
}

function hoursForPlace(place, startTime, zone) {
  if (!place || typeof place !== 'object') return null;
  const start = DateTime.fromISO(String(startTime || ''), { zone: 'utc' }).setZone(zone || 'UTC');
  const current = place.currentOpeningHours && typeof place.currentOpeningHours === 'object'
    ? place.currentOpeningHours
    : null;
  const regular = place.regularOpeningHours && typeof place.regularOpeningHours === 'object'
    ? place.regularOpeningHours
    : null;
  if (current && currentHoursCover(current, start)) return current;
  if (regular) return regular;
  return current;
}

function googleDay(local) {
  return local.weekday % 7;
}

function pointMinutes(point) {
  if (!point || typeof point !== 'object') return null;
  const hour = Number(point.hour);
  const minute = Number(point.minute || 0);
  if (!Number.isInteger(hour) || hour < 0 || hour > 23) return null;
  if (!Number.isInteger(minute) || minute < 0 || minute > 59) return null;
  return hour * 60 + minute;
}

function clockLabel(minutes) {
  const hour = Math.floor(minutes / 60);
  const minute = minutes % 60;
  return `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
}

function periodsForVisit(hours, local) {
  const periods = hours && Array.isArray(hours.periods) ? hours.periods : [];
  const dated = periods.filter((period) => periodDate(period && period.open));
  if (dated.length) {
    const visit = { year: local.year, month: local.month, day: local.day };
    return dated.filter((period) => sameLocalDate(periodDate(period.open), visit));
  }
  const day = googleDay(local);
  return periods.filter((period) => period && period.open && Number(period.open.day) === day);
}

function openWindow(period) {
  const open = pointMinutes(period && period.open);
  if (open == null) return null;
  if (!period.close) return { open, close: 24 * 60, allDay: true };
  const close = pointMinutes(period.close);
  if (close == null) return null;
  if (Number(period.close.day) !== Number(period.open.day) || close <= open) {
    return { open, close: close + 24 * 60, allDay: false };
  }
  return { open, close, allDay: false };
}

function hoursNoteForVisit(hours, startTime, endTime, zone) {
  if (!hours || typeof hours !== 'object') return '';
  const start = DateTime.fromISO(String(startTime || ''), { zone: 'utc' }).setZone(zone || 'UTC');
  const end = DateTime.fromISO(String(endTime || ''), { zone: 'utc' }).setZone(zone || 'UTC');
  if (!start.isValid) return '';
  const startMinutes = start.hour * 60 + start.minute;
  const endMinutes = end.isValid
    ? (end.hour * 60 + end.minute + (end.startOf('day') > start.startOf('day') ? 24 * 60 : 0))
    : startMinutes;
  const windows = periodsForVisit(hours, start).map(openWindow).filter(Boolean);
  if (!windows.length) {
    if (Array.isArray(hours.periods) && hours.periods.length) {
      return 'Closed at this time';
    }
    const descriptions = Array.isArray(hours.weekdayDescriptions) ? hours.weekdayDescriptions : [];
    const line = descriptions.find((text) => String(text || '').toLowerCase().includes('closed'));
    if (line || (Array.isArray(hours.periods) && hours.periods.length === 0)) {
      return 'Closed at this time';
    }
    return '';
  }
  if (windows.some((window) => window.allDay)) return '';
  const covering = windows.find((window) => startMinutes >= window.open && startMinutes < window.close);
  if (covering) {
    if (endMinutes > covering.close) return 'Closed at this time';
    return '';
  }
  const later = windows
    .filter((window) => window.open > startMinutes)
    .sort((left, right) => left.open - right.open)[0];
  if (later) return `Opens at ${clockLabel(later.open)}`;
  return 'Closed at this time';
}

function durationSeconds(route) {
  const raw = route && route.duration;
  const written = typeof raw === 'string'
    ? raw
    : (raw && (raw.seconds != null ? String(raw.seconds) : ''));
  const match = /^(-?\d+(?:\.\d+)?)s?$/.exec(String(written || '').trim());
  if (!match) return null;
  const seconds = Number(match[1]);
  if (!Number.isFinite(seconds) || seconds <= 0) return null;
  return seconds;
}

function mapsDurationMinutes(payload) {
  const picked = mapsTransitRoute(payload);
  return picked && picked.minutes != null ? picked.minutes : null;
}

function transitStopTimes(route) {
  const legs = route && Array.isArray(route.legs) ? route.legs : [];
  const steps = [];
  for (const leg of legs) {
    const rows = leg && Array.isArray(leg.steps) ? leg.steps : [];
    for (const step of rows) {
      if (step && step.transitDetails && typeof step.transitDetails === 'object') {
        steps.push(step.transitDetails);
      }
    }
  }
  if (!steps.length) return { departureTime: '', arrivalTime: '' };
  const first = steps[0].stopDetails && typeof steps[0].stopDetails === 'object'
    ? steps[0].stopDetails
    : {};
  const last = steps[steps.length - 1].stopDetails && typeof steps[steps.length - 1].stopDetails === 'object'
    ? steps[steps.length - 1].stopDetails
    : {};
  return {
    departureTime: typeof first.departureTime === 'string' ? first.departureTime.trim() : '',
    arrivalTime: typeof last.arrivalTime === 'string' ? last.arrivalTime.trim() : '',
  };
}

function mapsTransitRoute(payload) {
  const routes = payload && Array.isArray(payload.routes) ? payload.routes : [];
  let best = null;
  for (const route of routes) {
    const seconds = durationSeconds(route);
    const times = transitStopTimes(route);
    if (seconds == null && !times.departureTime) continue;
    const minutes = seconds == null ? null : Math.round(seconds / 60);
    const candidate = {
      seconds,
      minutes: minutes > 0 ? minutes : null,
      departureTime: times.departureTime,
      arrivalTime: times.arrivalTime,
    };
    if (!best) {
      best = candidate;
      continue;
    }
    if (candidate.seconds != null && (best.seconds == null || candidate.seconds < best.seconds)) {
      best = candidate;
    }
  }
  return best;
}

function departureClock(iso, zone) {
  const text = String(iso || '').trim();
  if (!text) return '';
  let local = DateTime.fromISO(text, { setZone: true });
  if (!local.isValid) local = DateTime.fromISO(text, { zone: 'utc' });
  if (!local.isValid) return '';
  local = local.setZone(zone || 'UTC');
  if (!local.isValid) return '';
  return `${local.hour}:${String(local.minute).padStart(2, '0')}`;
}

function departureNote(departureTime, arrivalTime, zone) {
  const departs = departureClock(departureTime, zone);
  if (!departs) return '';
  const arrives = departureClock(arrivalTime, zone);
  if (arrives) return `Departs ${departs}, arrives ${arrives}`;
  return `Departs ${departs}`;
}

function sharpTransitDifference(proposed, maps) {
  if (!Number.isInteger(proposed) || !Number.isInteger(maps)) return false;
  const diff = Math.abs(proposed - maps);
  if (diff < 10) return false;
  return diff >= 15 || diff / Math.max(proposed, 1) >= 0.4;
}

function transitNote(proposed, maps, departureText) {
  const departure = clip(departureText, 80);
  let duration = '';
  if (Number.isInteger(maps) && maps > 0) {
    duration = sharpTransitDifference(proposed, maps)
      ? `Proposed ${proposed}m, Maps ~${maps}m`
      : `Maps ~${maps}m`;
  }
  if (departure && duration) return `${departure}. ${duration}`;
  return departure || duration;
}

function isHoursActivity(activity) {
  return HOURS_TYPES.has(String(activity && activity.type || '').trim());
}

function isTransitActivity(activity) {
  const type = String(activity && activity.type || '').trim();
  if (TRANSIT_TYPES.has(type)) return true;
  const name = String(activity && activity.name || '').toLowerCase();
  return type === 'activity' && /\bbus\b/.test(name);
}

function placeQuery(activity, destination) {
  const name = clip(activity && activity.name, 120);
  const location = clip(activity && activity.location, 120);
  const city = clip(destination, 80);
  return [name, location, city].filter(Boolean).join(', ');
}

function stopText(activity) {
  if (!activity) return '';
  return clip(activity.location, 120) || clip(activity.name, 120);
}

function transitEnds(activities, index, destination) {
  const rows = Array.isArray(activities) ? activities : [];
  const current = rows[index];
  const previous = index > 0 ? rows[index - 1] : null;
  const next = index + 1 < rows.length ? rows[index + 1] : null;
  const origin = stopText(previous) || clip(destination, 120);
  let arrival = stopText(current);
  if (!arrival || (origin && normalizeName(arrival) === normalizeName(origin))) {
    arrival = stopText(next) || clip(current && current.name, 120);
  }
  if (!origin || !arrival || normalizeName(origin) === normalizeName(arrival)) {
    return null;
  }
  return { origin, destination: arrival };
}

async function defaultPost(url, body, headers, timeoutMs) {
  const timeout = Number(timeoutMs);
  const res = await axios.post(url, body, {
    timeout: Number.isFinite(timeout) && timeout > 0
      ? Math.min(timeout, LOOKUP_TIMEOUT_MS)
      : LOOKUP_TIMEOUT_MS,
    headers,
    validateStatus: () => true,
  });
  return { status: res.status, body: res.data };
}

async function searchPlaceHours(query, key, post, timeoutMs) {
  const textQuery = clip(query, 200);
  if (!textQuery || !key) return null;
  const fetchPlace = post || defaultPost;
  let res;
  try {
    res = await fetchPlace(SEARCH_URL, { textQuery, pageSize: 3 }, {
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': key,
      'X-Goog-FieldMask': SEARCH_MASK,
    }, timeoutMs);
  } catch (_) {
    return null;
  }
  if (!res || res.status < 200 || res.status >= 300) return null;
  const places = res.body && Array.isArray(res.body.places) ? res.body.places : [];
  return clearPlaceMatch(textQuery.split(',')[0], places);
}

async function lookupTransitRoute(origin, destination, departure, key, post, timeoutMs) {
  if (!origin || !destination || !key) return null;
  const when = departure instanceof Date && !Number.isNaN(departure.getTime())
    ? departure
    : new Date();
  const fetchRoute = post || defaultPost;
  let res;
  try {
    res = await fetchRoute(ROUTES_URL, {
      origin: { address: origin },
      destination: { address: destination },
      travelMode: 'TRANSIT',
      departureTime: when.toISOString(),
    }, {
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': key,
      'X-Goog-FieldMask': ROUTES_MASK,
    }, timeoutMs);
  } catch (_) {
    return null;
  }
  if (!res || res.status < 200 || res.status >= 300) return null;
  return mapsTransitRoute(res.body);
}

function withNotes(activity, notes) {
  const next = { ...activity };
  if (notes.hoursNote) next.hoursNote = notes.hoursNote;
  if (notes.transitNote) next.transitNote = notes.transitNote;
  if (Number.isInteger(notes.mapsDurationMinutes) && notes.mapsDurationMinutes > 0) {
    next.mapsDurationMinutes = notes.mapsDurationMinutes;
  }
  return next;
}

// Adds opening-hours and transit notes. A lookup miss leaves that item unchanged.
// Failures stay local to the item and never reject the proposal.
async function enrichPlanDayActivities(activities, options = {}) {
  const rows = Array.isArray(activities) ? activities.map((activity) => ({ ...activity })) : [];
  if (!rows.length) return rows;
  const key = googleMapsKey();
  if (!key) return rows;
  const zone = clip(options.zone, 80) || 'UTC';
  const destination = clip(options.destination, 120);
  const post = options.post;
  const requested = Number(options.budgetMs);
  const budget = Number.isFinite(requested) && requested > 0
    ? Math.min(requested, ENRICH_BUDGET_MS)
    : (options.budgetMs == null || options.budgetMs === '' ? ENRICH_BUDGET_MS : 0);
  if (!budget) return rows;
  const deadline = Date.now() + budget;

  const jobs = rows.map(async (activity, index) => {
    const left = deadline - Date.now();
    if (left <= 0) return activity;
    const notes = {};
    try {
      if (isHoursActivity(activity) && (clip(activity.name, 120) || clip(activity.location, 120))) {
        const place = await searchPlaceHours(placeQuery(activity, destination), key, post, left);
        const note = hoursNoteForVisit(
          hoursForPlace(place, activity.startTime, zone),
          activity.startTime,
          activity.endTime,
          zone,
        );
        if (note) notes.hoursNote = note;
      }
      if (isTransitActivity(activity)) {
        const ends = transitEnds(rows, index, destination);
        const transitLeft = deadline - Date.now();
        if (ends && transitLeft > 0) {
          const departure = activity.startTime ? new Date(activity.startTime) : new Date();
          const maps = await lookupTransitRoute(
            ends.origin,
            ends.destination,
            departure,
            key,
            post,
            transitLeft,
          );
          if (maps) {
            const departureText = departureNote(maps.departureTime, maps.arrivalTime, zone);
            if (maps.minutes != null) notes.mapsDurationMinutes = maps.minutes;
            notes.transitNote = transitNote(activity.durationMinutes, maps.minutes, departureText);
          }
        }
      }
    } catch (_) {
      return activity;
    }
    return withNotes(activity, notes);
  });

  const work = Promise.all(jobs.map((job) => job.catch(() => null)));
  let timer;
  const expired = new Promise((resolve) => {
    timer = setTimeout(() => resolve(null), budget);
  });
  const settled = await Promise.race([work, expired]);
  clearTimeout(timer);
  if (!settled) return rows;
  return settled.map((activity, index) => activity || rows[index]);
}

module.exports = {
  SEARCH_URL,
  ROUTES_URL,
  clearPlaceMatch,
  hoursForPlace,
  hoursNoteForVisit,
  mapsDurationMinutes,
  mapsTransitRoute,
  departureNote,
  sharpTransitDifference,
  transitNote,
  transitEnds,
  isTransitActivity,
  enrichPlanDayActivities,
};
