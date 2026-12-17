const { normalizeAirportCode } = require('./airports');
const { trimmed } = require('./activityPlace');
const {
  googleMapsKey,
  geocodeUrl,
  requestGoogle,
  firstLatLng,
  isPng,
  googleErrorMessage,
  bodyText,
  GEOCODE_URL,
  STATIC_URL,
  MAP_SIZE,
} = require('./placeMap');

// Static Maps marker labels are a single character, so the 3-letter code is
// carried by the caption. Pins mark each airport. The path is geodesic.
const PATH_COLOR = '0x0D7377ff';
const MARKER_COLOR = '0x0D7377';
const PATH_WEIGHT = '4';
const PATH_CACHE_TTL_MS = 24 * 60 * 60 * 1000;
const PATH_CACHE_MAX = 100;
const GEO_CACHE_TTL_MS = 7 * 24 * 60 * 60 * 1000;
const GEO_CACHE_MAX = 1000;

const pathCache = new Map();
const geoCache = new Map();

function activitiesCollection() {
  const mongoose = require('mongoose');
  return mongoose.connection.db.collection('activities');
}

function readCache(cache, key, now) {
  const hit = cache.get(key);
  if (!hit) return null;
  if (hit.expiresAt <= now) {
    cache.delete(key);
    return null;
  }
  return hit.value;
}

function storeCache(cache, key, value, now, ttl, max) {
  if (cache.has(key)) cache.delete(key);
  while (cache.size >= max) {
    const oldest = cache.keys().next().value;
    if (oldest == null) break;
    cache.delete(oldest);
  }
  cache.set(key, { value, expiresAt: now + ttl });
}

function clearFlightPathCache() {
  pathCache.clear();
  geoCache.clear();
}

function geocodeAddressUrl(address, key) {
  const params = new URLSearchParams({ address, key });
  return `${GEOCODE_URL}?${params.toString()}`;
}

function airportLatLng(text) {
  try {
    const data = JSON.parse(text);
    const results = data && Array.isArray(data.results) ? data.results : [];
    const airport = results.find((row) => Array.isArray(row.types) && row.types.includes('airport'));
    const chosen = airport || results[0];
    const loc = chosen && chosen.geometry && chosen.geometry.location;
    const lat = loc && loc.lat;
    const lng = loc && loc.lng;
    if (typeof lat === 'number' && typeof lng === 'number') return { lat, lng };
    return null;
  } catch (_) {
    return firstLatLng(text);
  }
}

function stopFrom(code, name, placeId) {
  const coded = normalizeAirportCode(code);
  if (coded.code) {
    return { key: coded.code, kind: 'code', query: coded.code, label: coded.code };
  }
  const place = String(placeId || '').trim();
  if (place) {
    return { key: `place:${place}`, kind: 'place', query: place, label: '' };
  }
  const text = String(name || '').trim();
  if (!text) return null;
  return { key: text.toLowerCase(), kind: 'name', query: text, label: text };
}

function stopFromToken(value) {
  const text = String(value || '').trim();
  if (!text) return null;
  if (/^place:/i.test(text)) return stopFrom('', '', text.slice(6));
  return stopFrom(text, text);
}

function dedupeStops(stops) {
  const next = [];
  for (const stop of stops) {
    if (!stop) continue;
    const prev = next[next.length - 1];
    if (prev && prev.key === stop.key) continue;
    next.push(stop);
  }
  return next;
}

function stopsFromQuery(values) {
  const list = Array.isArray(values) ? values : (values == null ? [] : [values]);
  return dedupeStops(list.map(stopFromToken));
}

function legsOf(activity) {
  if (activity && Array.isArray(activity.legs) && activity.legs.length) return activity.legs;
  return [{
    originCode: activity && activity.originCode,
    origin: activity && activity.origin,
    destinationCode: activity && activity.destinationCode,
    destination: activity && activity.destination,
  }];
}

// Leg origin then destination, in order. A repeated connection is kept once.
function orderedFlightStops(activity) {
  const stops = [];
  for (const leg of legsOf(activity || {})) {
    const row = leg || {};
    stops.push(stopFrom(row.originCode, row.origin, row.originPlaceId));
    stops.push(stopFrom(row.destinationCode, row.destination, row.destinationPlaceId));
  }
  return dedupeStops(stops);
}

function samePath(left, right) {
  if (left.length !== right.length) return false;
  for (let index = 0; index < left.length; index += 1) {
    if (left[index].key !== right[index].key) return false;
  }
  return true;
}

async function findFlightWithStops(planId, requested) {
  const plan = trimmed(planId);
  if (!plan || !requested || requested.length < 2) return null;
  const rows = await activitiesCollection().find({
    $expr: {
      $eq: [
        { $trim: { input: { $toString: { $ifNull: ['$planId', ''] } } } },
        plan,
      ],
    },
  }).project({
    type: 1,
    legs: 1,
    origin: 1,
    originCode: 1,
    destination: 1,
    destinationCode: 1,
    originGooglePlaceId: 1,
    destinationGooglePlaceId: 1,
  }).toArray();

  for (const row of rows) {
    const type = String(row.type || '').trim().toLowerCase();
    if (type === 'flight') {
      const stops = orderedFlightStops(row);
      if (samePath(stops, requested)) return stops;
      continue;
    }
    // Boating and Ferry store one origin Place ID and one destination Place ID.
    if (type === 'boating' || type === 'ferry') {
      const stops = endpointPlaceStops(row);
      if (stops.length >= 2 && samePath(stops, requested)) return stops;
    }
  }
  return null;
}

function endpointPlaceStops(activity) {
  const row = activity || {};
  return dedupeStops([
    stopFrom('', '', row.originGooglePlaceId),
    stopFrom('', '', row.destinationGooglePlaceId),
  ]);
}

function coord(value) {
  return Number(value).toFixed(5);
}

function flightStaticMapUrl(points, key) {
  const parts = [
    `size=${encodeURIComponent(MAP_SIZE)}`,
    'format=png',
  ];
  const seen = new Set();
  for (const point of points) {
    if (seen.has(point.key)) continue;
    seen.add(point.key);
    const marker = `color:${MARKER_COLOR}|${coord(point.lat)},${coord(point.lng)}`;
    parts.push(`markers=${encodeURIComponent(marker)}`);
  }
  const path = [
    'geodesic:true',
    `color:${PATH_COLOR}`,
    `weight:${PATH_WEIGHT}`,
    ...points.map((point) => `${coord(point.lat)},${coord(point.lng)}`),
  ].join('|');
  parts.push(`path=${encodeURIComponent(path)}`);
  parts.push(`key=${encodeURIComponent(key)}`);
  return `${STATIC_URL}?${parts.join('&')}`;
}

function addressFor(stop) {
  if (stop.kind === 'code') return `${stop.query} airport`;
  if (/airport/i.test(stop.query)) return stop.query;
  return `${stop.query} airport`;
}

async function locateStop(stop, key, fetchUrl, now) {
  const cacheKey = `${stop.kind}\n${stop.query}`;
  const cached = readCache(geoCache, cacheKey, now);
  if (cached) return { point: cached };

  const url = stop.kind === 'place'
    ? geocodeUrl(stop.query, key)
    : geocodeAddressUrl(addressFor(stop), key);
  const res = await requestGoogle(fetchUrl, url, 'Geocode', key);
  if (res && res.error) return { error: res.error };
  const text = bodyText(res && res.body);
  const location = airportLatLng(text);
  if (!location) {
    return { error: googleErrorMessage(text) || null };
  }
  storeCache(geoCache, cacheKey, location, now, GEO_CACHE_TTL_MS, GEO_CACHE_MAX);
  return { point: location };
}

async function fetchFlightPathPng(stops, { get } = {}) {
  const key = googleMapsKey();
  if (!key) return { status: 503, msg: 'Google Maps is not configured' };
  const path = Array.isArray(stops) ? stops.filter(Boolean) : [];
  if (path.length < 2) return { status: 400, msg: 'Need at least two airports' };

  const now = Date.now();
  const cacheKey = path.map((stop) => `${stop.kind}:${stop.query}`).join('\n');
  const cached = readCache(pathCache, cacheKey, now);
  if (cached) return { status: 200, png: cached, contentType: 'image/png' };

  const fetchUrl = get || defaultFetch;
  const points = [];
  let googleError = null;
  for (const stop of path) {
    const located = await locateStop(stop, key, fetchUrl, now);
    if (located.point) {
      points.push({ ...stop, lat: located.point.lat, lng: located.point.lng });
    } else if (located.error && located.error !== 'ZERO_RESULTS' && located.error !== 'NOT_FOUND') {
      googleError = located.error;
    }
  }

  const unique = new Set(points.map((point) => point.key));
  if (unique.size < 2) {
    if (googleError) return { status: 502, msg: googleError };
    return { status: 404, msg: 'Could not resolve the flight path' };
  }

  const mapRes = await requestGoogle(
    fetchUrl,
    flightStaticMapUrl(points, key),
    'Static Map',
    key,
  );
  if (mapRes && mapRes.error) return { status: 502, msg: mapRes.error };
  const body = mapRes && mapRes.body;
  if (isPng(body, mapRes && mapRes.contentType)) {
    const png = Buffer.from(body);
    storeCache(pathCache, cacheKey, png, now, PATH_CACHE_TTL_MS, PATH_CACHE_MAX);
    return { status: 200, png, contentType: 'image/png' };
  }
  const text = bodyText(body);
  return { status: 502, msg: googleErrorMessage(text) || 'Could not load map' };
}

async function defaultFetch(url) {
  const axios = require('axios');
  const res = await axios.get(url, {
    timeout: 15000,
    responseType: 'arraybuffer',
    validateStatus: () => true,
  });
  return {
    status: res.status,
    contentType: String((res.headers && res.headers['content-type']) || ''),
    body: Buffer.from(res.data || []),
  };
}

module.exports = {
  orderedFlightStops,
  stopsFromQuery,
  findFlightWithStops,
  fetchFlightPathPng,
  flightStaticMapUrl,
  geocodeAddressUrl,
  clearFlightPathCache,
  PATH_COLOR,
};
