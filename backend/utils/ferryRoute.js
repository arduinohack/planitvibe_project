const axios = require('axios');
const { googleMapsKey, redactKey } = require('./placeMap');
const { hasOwnKey } = require('./placeAutocomplete');
const { recordAiUsage } = require('./aiUsage');
const {
  INSUFFICIENT_MESSAGE,
  PLACES_CREDIT_COST,
  getBalance,
  deduct,
} = require('./aiCredits');

const ROUTE_URL = 'https://routes.googleapis.com/directions/v2:computeRoutes';
// FERRY is a transit vehicle, not an allowedTravelModes value. Alternatives
// are requested and a route is kept only when a step uses a ferry.
const FIELD_MASK = [
  'routes.duration',
  'routes.legs.steps.transitDetails.transitLine.vehicle.type',
].join(',');

function text(value) {
  return typeof value === 'string' ? value.trim() : '';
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

function isFerryVehicle(type) {
  const name = String(type || '').trim().toUpperCase();
  return name === 'FERRY' || name.endsWith('.FERRY');
}

function routeUsesFerry(route) {
  const legs = route && Array.isArray(route.legs) ? route.legs : [];
  for (const leg of legs) {
    const steps = leg && Array.isArray(leg.steps) ? leg.steps : [];
    for (const step of steps) {
      const vehicle = step
        && step.transitDetails
        && step.transitDetails.transitLine
        && step.transitDetails.transitLine.vehicle;
      if (isFerryVehicle(vehicle && vehicle.type)) return true;
    }
  }
  return false;
}

// Shortest transit route that includes a ferry. No ferry step is no route.
function pickFerryDurationMinutes(payload) {
  const routes = payload && Array.isArray(payload.routes) ? payload.routes : [];
  let best = null;
  for (const route of routes) {
    if (!routeUsesFerry(route)) continue;
    const seconds = durationSeconds(route);
    if (seconds == null) continue;
    if (best == null || seconds < best) best = seconds;
  }
  if (best == null) return null;
  const minutes = Math.round(best / 60);
  return minutes > 0 ? minutes : null;
}

function departureDate(value) {
  if (value instanceof Date && !Number.isNaN(value.getTime())) return value;
  if (typeof value === 'string' && value.trim()) {
    const date = new Date(value);
    if (!Number.isNaN(date.getTime())) return date;
  }
  return null;
}

function routeRequest(origin, destination, departure, key) {
  return {
    url: ROUTE_URL,
    body: {
      origin: { placeId: origin },
      destination: { placeId: destination },
      travelMode: 'TRANSIT',
      departureTime: departure.toISOString(),
      computeAlternativeRoutes: true,
    },
    headers: {
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': key,
      'X-Goog-FieldMask': FIELD_MASK,
    },
  };
}

async function defaultPost(url, body, headers) {
  const res = await axios.post(url, body, {
    timeout: 15000,
    headers,
    validateStatus: () => true,
  });
  return { status: res.status, body: res.data };
}

function noRoute() {
  return { status: 200, durationMinutes: 0, noRoute: true };
}

// Transit duration for two different Place IDs. A usable ferry duration
// deducts 0.5 the same way a Places selection does. A user-owned key does
// not. Failure, no ferry, and an empty result do not deduct.
async function ferryTransitDuration({
  originPlaceId,
  destinationPlaceId,
  departureTime,
  userId,
  aiClient,
  post,
} = {}) {
  const origin = text(originPlaceId);
  const destination = text(destinationPlaceId);
  if (!origin || !destination) {
    return { status: 400, msg: 'Origin and destination Place IDs are required' };
  }
  if (origin === destination) return noRoute();
  const departure = departureDate(departureTime);
  if (!departure) return { status: 400, msg: 'Departure time is required' };

  const key = googleMapsKey();
  if (!key) return { status: 503, msg: 'Google Maps is not configured' };

  const ownKey = hasOwnKey(aiClient);
  if (!ownKey) {
    const balance = await getBalance(userId);
    if (!(balance >= PLACES_CREDIT_COST)) {
      return { status: 402, msg: INSUFFICIENT_MESSAGE };
    }
  }

  const request = routeRequest(origin, destination, departure, key);
  const fetchRoutes = post || defaultPost;
  let res;
  try {
    res = await fetchRoutes(request.url, request.body, request.headers);
  } catch (error) {
    redactKey(error && error.message, key);
    return noRoute();
  }
  if (!res || res.status < 200 || res.status >= 300) return noRoute();

  const minutes = pickFerryDurationMinutes(res.body);
  if (minutes == null) return noRoute();

  if (!ownKey) {
    const paid = await deduct(userId, PLACES_CREDIT_COST);
    if (!paid || !paid.ok) {
      return { status: 402, msg: INSUFFICIENT_MESSAGE };
    }
  }
  await recordAiUsage({
    userId,
    feature: 'placeSearch',
    provider: 'google',
    usedUserKey: ownKey,
    success: true,
    credits: ownKey ? undefined : PLACES_CREDIT_COST,
  });
  return { status: 200, durationMinutes: minutes, noRoute: false };
}

module.exports = {
  ferryTransitDuration,
  pickFerryDurationMinutes,
  routeRequest,
  ROUTE_URL,
  FIELD_MASK,
};
