const axios = require('axios');
const { DateTime, IANAZone } = require('luxon');
const WeatherCache = require('../models/WeatherCache');
const { googleMapsKey, geocodeUrl } = require('./placeMap');

const FORECAST_URL = 'https://api.open-meteo.com/v1/forecast';
// Open-Meteo’s forecast window. A later start is not requested.
const FORECAST_WINDOW_MS = 14 * 24 * 60 * 60 * 1000;
// Inside the 3–6 hour window. Mongo also drops the row at expiresAt.
const CACHE_MS = 4 * 60 * 60 * 1000;
// Beaufort 2 starts near 6 km/h. Fresh breeze starts near 29 km/h.
const STILL_MAX_KMH = 6;
const BREEZE_MAX_KMH = 29;
const GUSTY_KMH = 40;
const GUSTY_SPREAD_KMH = 15;

function finiteNumber(value) {
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  if (typeof value === 'string' && value.trim()) {
    const parsed = Number(value);
    if (Number.isFinite(parsed)) return parsed;
  }
  return null;
}

function roundCoord(value) {
  return Math.round(value * 100) / 100;
}

function temperatureUnit(value) {
  return String(value || '').trim().toLowerCase() === 'c' ? 'c' : 'f';
}

function feelsLike(celsius, unit) {
  if (!Number.isFinite(celsius)) return null;
  const converted = temperatureUnit(unit) === 'c' ? celsius : (celsius * 9) / 5 + 32;
  return Math.round(converted);
}

// Open-Meteo uses WMO codes. Rain, fog, and storms stay in the cloudy bucket.
function conditionFromCode(code) {
  const n = finiteNumber(code);
  if (n == null || !Number.isInteger(n)) return null;
  if (n === 0 || n === 1) return 'clear';
  if (n === 2) return 'partlyCloudy';
  if (n === 3 || (n >= 45 && n <= 99)) return 'cloudy';
  return null;
}

function windFromSpeed(speed, gust) {
  const sustained = Number.isFinite(speed) ? speed : 0;
  const peak = Number.isFinite(gust) ? gust : sustained;
  if (peak >= GUSTY_KMH || (peak - sustained >= GUSTY_SPREAD_KMH && peak >= 20)) {
    return 'gusty';
  }
  if (sustained >= BREEZE_MAX_KMH) return 'windy';
  if (sustained >= STILL_MAX_KMH) return 'lightBreeze';
  return 'still';
}

// Moon when the activity ends after sunset, or sits entirely outside daylight.
function activityIsNight(start, end, sunrise, sunset) {
  if (!start || !start.isValid || !sunset || !sunset.isValid) return false;
  const finish = end && end.isValid ? end : start;
  const endsAfterSunset = finish > sunset;
  const entirelyAfterSunset = start >= sunset;
  const entirelyBeforeSunrise = sunrise && sunrise.isValid && finish <= sunrise;
  if (endsAfterSunset || entirelyAfterSunset || entirelyBeforeSunrise) return true;
  if (sunrise && sunrise.isValid) return !(start < sunset && finish > sunrise);
  return false;
}

function hasUsableLocation(event) {
  return Boolean(storedPoint(event) || placeIdOf(event));
}

// True when the start is before midnight at the beginning of today in [zone].
function isBeforeToday(start, now, zone) {
  const when = start instanceof Date ? start : new Date(start);
  const clock = now instanceof Date ? now : new Date(now);
  if (!Number.isFinite(when.getTime()) || !Number.isFinite(clock.getTime())) return false;
  const name = String(zone || '').trim();
  const zoneName = name && IANAZone.isValidZone(name) ? name : 'UTC';
  const startOfToday = DateTime.fromJSDate(clock, { zone: zoneName }).startOf('day');
  if (!startOfToday.isValid) return false;
  return when.getTime() < startOfToday.toUTC().toMillis();
}

// True when the start is more than 14 days after now. The same instant is still in range.
function isBeyondForecastWindow(start, now) {
  const when = start instanceof Date ? start : new Date(start);
  const ms = when.getTime();
  const clock = now instanceof Date ? now : new Date(now);
  if (!Number.isFinite(ms) || !Number.isFinite(clock.getTime())) return false;
  return ms > clock.getTime() + FORECAST_WINDOW_MS;
}

function placeIdOf(event) {
  let id = String(event && event.googlePlaceId || '').trim();
  if (id.startsWith('places/')) id = id.slice('places/'.length);
  return id;
}

function storedPoint(event) {
  const extras = event && event.extras && typeof event.extras === 'object' ? event.extras : {};
  const lat = finiteNumber(event && event.latitude)
    ?? finiteNumber(event && event.lat)
    ?? finiteNumber(extras.latitude)
    ?? finiteNumber(extras.lat);
  const lng = finiteNumber(event && event.longitude)
    ?? finiteNumber(event && event.lng)
    ?? finiteNumber(extras.longitude)
    ?? finiteNumber(extras.lng);
  if (lat == null || lng == null) return null;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
  return { lat, lng };
}

function eventZone(event) {
  const candidates = [
    event && event.relevantTimeZone,
    event && event.startTimeZone,
    event && event.timeZone,
  ];
  for (const value of candidates) {
    const zone = String(value || '').trim();
    if (zone && IANAZone.isValidZone(zone)) return zone;
  }
  return 'UTC';
}

function hourSlot(event) {
  if (!event || event.startTime == null) return null;
  const zone = eventZone(event);
  const start = DateTime.fromJSDate(new Date(event.startTime), { zone });
  if (!start.isValid) return null;
  const hour = start.startOf('hour');
  return {
    zone,
    day: hour.toFormat('yyyy-MM-dd'),
    hour: hour.toFormat('HH'),
    label: hour.toFormat("yyyy-MM-dd'T'HH"),
  };
}

function cacheKey(point, slot) {
  return [
    roundCoord(point.lat).toFixed(2),
    roundCoord(point.lng).toFixed(2),
    slot.day,
    slot.hour,
  ].join('|');
}

function instantOf(event, field) {
  if (!event || event[field] == null || event[field] === '') return null;
  const parsed = DateTime.fromJSDate(new Date(event[field]));
  return parsed.isValid ? parsed : null;
}

function presentWeather(raw, event, unit) {
  const condition = conditionFromCode(raw && raw.weatherCode);
  const feels = feelsLike(raw && raw.feelsLikeC, unit);
  if (!condition || feels == null || !raw || !raw.sunset) return null;
  const sunset = DateTime.fromISO(raw.sunset);
  const sunrise = raw.sunrise ? DateTime.fromISO(raw.sunrise) : null;
  return {
    feelsLike: feels,
    unit: temperatureUnit(unit),
    condition,
    isNight: activityIsNight(instantOf(event, 'startTime'), instantOf(event, 'endTime'), sunrise, sunset),
    wind: windFromSpeed(raw.windSpeed, raw.windGust),
  };
}

function localInstant(text, zone) {
  if (typeof text !== 'string' || !text.trim()) return null;
  const parsed = DateTime.fromISO(text, { zone });
  if (!parsed.isValid) return null;
  return parsed.toUTC().toISO();
}

function numberAt(list, index) {
  if (!Array.isArray(list) || index < 0 || index >= list.length) return null;
  return finiteNumber(list[index]);
}

function forecastFromPayload(data, slot) {
  if (!data || typeof data !== 'object') return null;
  const hourly = data.hourly || {};
  const times = Array.isArray(hourly.time) ? hourly.time : [];
  const index = times.findIndex((value) => String(value || '').startsWith(slot.label));
  if (index < 0) return null;
  const feelsLikeC = numberAt(hourly.apparent_temperature, index);
  const weatherCode = numberAt(hourly.weather_code, index);
  if (feelsLikeC == null || weatherCode == null) return null;
  const daily = data.daily || {};
  const days = Array.isArray(daily.time) ? daily.time : [];
  let dayIndex = days.findIndex((value) => String(value || '').startsWith(slot.day));
  if (dayIndex < 0) dayIndex = 0;
  const zone = typeof data.timezone === 'string' && data.timezone.trim()
    ? data.timezone.trim()
    : slot.zone;
  const sunset = localInstant(
    Array.isArray(daily.sunset) ? daily.sunset[dayIndex] : '',
    zone,
  );
  if (!sunset) return null;
  return {
    feelsLikeC,
    weatherCode,
    windSpeed: numberAt(hourly.wind_speed_10m, index) || 0,
    windGust: numberAt(hourly.wind_gusts_10m, index),
    sunrise: localInstant(
      Array.isArray(daily.sunrise) ? daily.sunrise[dayIndex] : '',
      zone,
    ),
    sunset,
  };
}

function forecastUrl(point, slot) {
  const params = new URLSearchParams({
    latitude: String(roundCoord(point.lat)),
    longitude: String(roundCoord(point.lng)),
    hourly: 'apparent_temperature,weather_code,wind_speed_10m,wind_gusts_10m',
    daily: 'sunrise,sunset',
    temperature_unit: 'celsius',
    wind_speed_unit: 'kmh',
    timezone: slot.zone,
    start_date: slot.day,
    end_date: slot.day,
  });
  return `${FORECAST_URL}?${params.toString()}`;
}

async function defaultGet(url) {
  const res = await axios.get(url, {
    timeout: 8000,
    validateStatus: () => true,
  });
  return { status: res.status, data: res.data };
}

function fresh(doc, now) {
  if (!doc || !doc.expiresAt) return false;
  return new Date(doc.expiresAt).getTime() > now.getTime();
}

async function readCache(key, now) {
  const doc = await WeatherCache.findOne({ key }).lean();
  if (!fresh(doc, now)) return null;
  return doc;
}

async function writeCache(key, fields, now) {
  await WeatherCache.updateOne(
    { key },
    { $set: { ...fields, expiresAt: new Date(now.getTime() + CACHE_MS) } },
    { upsert: true },
  );
}

function pointFromGeocode(data) {
  const loc = data && data.results && data.results[0]
    && data.results[0].geometry && data.results[0].geometry.location;
  const lat = finiteNumber(loc && loc.lat);
  const lng = finiteNumber(loc && loc.lng);
  if (lat == null || lng == null) return null;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
  return { lat, lng };
}

async function geocodePlace(placeId, get) {
  const key = googleMapsKey();
  if (!key || !placeId) return null;
  try {
    const res = await get(geocodeUrl(placeId, key));
    if (!res || res.status < 200 || res.status >= 300) return null;
    return pointFromGeocode(res.data);
  } catch (_) {
    return null;
  }
}

async function resolvePoint(event, get, now) {
  const stored = storedPoint(event);
  if (stored) return stored;
  const placeId = placeIdOf(event);
  if (!placeId) return null;
  const cached = await readCache(`place:${placeId}`, now);
  const lat = finiteNumber(cached && cached.lat);
  const lng = finiteNumber(cached && cached.lng);
  if (lat != null && lng != null) return { lat, lng };
  const point = await geocodePlace(placeId, get);
  if (!point) return null;
  await writeCache(`place:${placeId}`, { lat: point.lat, lng: point.lng }, now);
  return point;
}

async function loadForecast(key, point, slot, get, now) {
  const cached = await readCache(key, now);
  if (cached && cached.sunset && finiteNumber(cached.feelsLikeC) != null) {
    return cached;
  }
  let res;
  try {
    res = await get(forecastUrl(point, slot));
  } catch (_) {
    return null;
  }
  if (!res || res.status < 200 || res.status >= 300) return null;
  const parsed = forecastFromPayload(res.data, slot);
  if (!parsed) return null;
  await writeCache(key, parsed, now);
  return parsed;
}

// Adds event.weather when a location can be used. Past and far starts skip the network. Never throws.
async function attachActivityWeather(events, { unit, now, get } = {}) {
  if (!Array.isArray(events) || events.length === 0) return events;
  const fetchJson = get || defaultGet;
  const clock = now instanceof Date ? now : new Date();
  try {
    const groups = new Map();
    for (const event of events) {
      if (!hasUsableLocation(event)) continue;
      if (isBeforeToday(event.startTime, clock, eventZone(event))) {
        event.weather = { available: false, reason: 'past' };
        continue;
      }
      if (isBeyondForecastWindow(event.startTime, clock)) {
        event.weather = { available: false, reason: 'tooFar' };
        continue;
      }
      const slot = hourSlot(event);
      if (!slot) continue;
      const point = await resolvePoint(event, fetchJson, clock);
      if (!point) continue;
      const key = cacheKey(point, slot);
      if (!groups.has(key)) groups.set(key, { point, slot, events: [] });
      groups.get(key).events.push(event);
    }
    await Promise.all([...groups.entries()].map(async ([key, group]) => {
      const raw = await loadForecast(key, group.point, group.slot, fetchJson, clock);
      if (!raw) return;
      for (const event of group.events) {
        const weather = presentWeather(raw, event, unit);
        if (weather) event.weather = weather;
      }
    }));
  } catch (err) {
    console.error('Activity weather error:', err.message || err);
  }
  return events;
}

module.exports = {
  attachActivityWeather,
  temperatureUnit,
  feelsLike,
  conditionFromCode,
  windFromSpeed,
  activityIsNight,
  storedPoint,
  hasUsableLocation,
  isBeforeToday,
  isBeyondForecastWindow,
  FORECAST_WINDOW_MS,
  cacheKey,
  hourSlot,
  forecastUrl,
  forecastFromPayload,
  presentWeather,
  CACHE_MS,
  FORECAST_URL,
};
