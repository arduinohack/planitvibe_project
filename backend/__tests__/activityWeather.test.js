jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const axios = require('axios');
const request = require('supertest');
const mongoose = require('mongoose');
const { DateTime } = require('luxon');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const WeatherCache = require('../models/WeatherCache');
const { Event } = require('../models/Event');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const {
  activityIsNight,
  conditionFromCode,
  feelsLike,
  isBeforeToday,
  isBeyondForecastWindow,
  storedPoint,
  windFromSpeed,
} = require('../utils/activityWeather');

jest.setTimeout(30000);

function forecastFor(url) {
  const text = String(url);
  const day = (/start_date=(\d{4}-\d{2}-\d{2})/.exec(text) || [])[1] || '2026-08-02';
  const zone = decodeURIComponent((/timezone=([^&]+)/.exec(text) || [])[1] || 'UTC');
  return {
    timezone: zone,
    hourly: {
      time: [`${day}T04:00`, `${day}T14:00`, `${day}T19:00`],
      apparent_temperature: [10, 22.2, 18],
      weather_code: [3, 2, 0],
      wind_speed_10m: [2, 12, 10],
      wind_gusts_10m: [3, 18, 50],
    },
    daily: {
      time: [day],
      sunrise: [`${day}T06:00`],
      sunset: [`${day}T20:00`],
    },
  };
}

function utcHourToday(hour, minute = 0) {
  const day = new Date().toISOString().slice(0, 10);
  const hh = String(hour).padStart(2, '0');
  const mm = String(minute).padStart(2, '0');
  return `${day}T${hh}:${mm}:00.000Z`;
}

let mongo;
let getSpy;
let previousMapsKey;

function meteoCalls() {
  return getSpy.mock.calls.filter((call) => String(call[0]).includes('open-meteo'));
}

function geocodeCalls() {
  return getSpy.mock.calls.filter((call) => String(call[0]).includes('geocode'));
}

async function registerAndLogin(email) {
  await allowRegister(email);
  const registerRes = await request(app)
    .post('/api/auth/register')
    .send({ firstName: 'Ada', lastName: 'Lovelace', email, password: 'password1', termsAccepted: true });
  await clearRegisterInvite(email);
  expect(registerRes.status).toBe(201);
  const loginRes = await request(app)
    .post('/api/auth/login')
    .send({ email, password: 'password1' });
  expect(loginRes.status).toBe(200);
  return {
    token: loginRes.body.token,
    userId: loginRes.body.user._id,
    temperatureUnit: loginRes.body.user.temperatureUnit,
  };
}

async function createPlan(token, timeZone = 'UTC') {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
      timeZone,
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

async function createActivity(token, planId, body) {
  const res = await request(app)
    .post('/api/activities')
    .set('Authorization', `Bearer ${token}`)
    .send({ planId, type: 'activity', ...body });
  expect(res.status).toBe(201);
  return res.body;
}

beforeAll(async () => {
  previousMapsKey = process.env.GOOGLE_MAPS_API_KEY;
  process.env.GOOGLE_MAPS_API_KEY = 'test-maps-key';
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

beforeEach(() => {
  getSpy = jest.spyOn(axios, 'get').mockImplementation(async (url) => {
    const text = String(url);
    if (text.includes('open-meteo')) return { status: 200, data: forecastFor(text) };
    if (text.includes('geocode')) {
      return {
        status: 200,
        data: { results: [{ geometry: { location: { lat: 48.86, lng: 2.35 } } }] },
      };
    }
    return { status: 200, data: {} };
  });
});

afterEach(async () => {
  getSpy.mockRestore();
  await Promise.all([
    User.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    Event.deleteMany({}),
    WeatherCache.deleteMany({}),
  ]);
});

afterAll(async () => {
  if (previousMapsKey == null) delete process.env.GOOGLE_MAPS_API_KEY;
  else process.env.GOOGLE_MAPS_API_KEY = previousMapsKey;
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('activity weather mapping', () => {
  test('maps the code, the wind, and the temperature unit', () => {
    expect(conditionFromCode(0)).toBe('clear');
    expect(conditionFromCode(1)).toBe('clear');
    expect(conditionFromCode(2)).toBe('partlyCloudy');
    expect(conditionFromCode(3)).toBe('cloudy');
    expect(conditionFromCode(61)).toBe('cloudy');
    expect(conditionFromCode(95)).toBe('cloudy');
    expect(conditionFromCode(4)).toBeNull();
    expect(windFromSpeed(2, 3)).toBe('still');
    expect(windFromSpeed(12, 18)).toBe('lightBreeze');
    expect(windFromSpeed(30, 34)).toBe('windy');
    expect(windFromSpeed(10, 50)).toBe('gusty');
    expect(windFromSpeed(10, 30)).toBe('gusty');
    expect(feelsLike(22.2, 'f')).toBe(72);
    expect(feelsLike(22.2, 'c')).toBe(22);
    expect(storedPoint({ extras: { lat: 48.86, lng: 2.35 } })).toEqual({
      lat: 48.86,
      lng: 2.35,
    });
    expect(storedPoint({ latitude: 120, longitude: 2 })).toBeNull();
  });

  test('uses the moon when the activity ends after sunset or sits before sunrise', () => {
    const sunrise = DateTime.fromISO('2026-08-02T06:00:00.000Z');
    const sunset = DateTime.fromISO('2026-08-02T20:00:00.000Z');
    const at = (hour) => DateTime.fromISO(`2026-08-02T${hour}:00:00.000Z`);
    expect(activityIsNight(at('14'), at('16'), sunrise, sunset)).toBe(false);
    expect(activityIsNight(at('19'), at('21'), sunrise, sunset)).toBe(true);
    expect(activityIsNight(at('04'), at('05'), sunrise, sunset)).toBe(true);
    expect(activityIsNight(at('21'), at('22'), sunrise, sunset)).toBe(true);
  });

  test('treats a start more than 14 days ahead as outside the forecast window', () => {
    const now = new Date('2026-08-01T12:00:00.000Z');
    const days = (count) => new Date(now.getTime() + count * 24 * 60 * 60 * 1000);
    expect(isBeyondForecastWindow(days(14), now)).toBe(false);
    expect(isBeyondForecastWindow(days(14.01), now)).toBe(true);
    expect(isBeyondForecastWindow(days(-2), now)).toBe(false);
  });

  test('treats a start before midnight in the plan zone as past', () => {
    const now = new Date('2026-12-09T15:00:00.000Z');
    expect(isBeforeToday('2026-12-09T04:00:00.000Z', now, 'America/New_York')).toBe(true);
    expect(isBeforeToday('2026-12-09T05:00:00.000Z', now, 'America/New_York')).toBe(false);
    expect(isBeforeToday('2026-12-09T04:00:00.000Z', now, 'UTC')).toBe(false);
    expect(isBeforeToday('2026-12-08T23:00:00.000Z', now, 'UTC')).toBe(true);
    expect(isBeforeToday('not-a-date', now, '')).toBe(false);
  });
});

describe('itinerary weather', () => {
  test('adds weather for a stored point or a place id and then uses the cache', async () => {
    const user = await registerAndLogin('ada-weather@example.com');
    expect(user.temperatureUnit).toBe('f');
    const planId = await createPlan(user.token);
    await createActivity(user.token, planId, {
      name: 'Louvre',
      startTime: utcHourToday(14),
      endTime: utcHourToday(16),
      latitude: 48.8606,
      longitude: 2.3376,
    });
    await createActivity(user.token, planId, {
      name: 'Dinner',
      startTime: utcHourToday(19),
      endTime: utcHourToday(21),
      latitude: 48.8606,
      longitude: 2.3376,
    });
    await createActivity(user.token, planId, {
      name: 'Dawn walk',
      startTime: utcHourToday(4),
      endTime: utcHourToday(5),
      latitude: 48.8606,
      longitude: 2.3376,
    });
    await createActivity(user.token, planId, {
      name: 'Museum',
      startTime: utcHourToday(14, 30),
      endTime: utcHourToday(15),
      googlePlaceId: 'ChIJtest',
    });
    await createActivity(user.token, planId, {
      name: 'Note',
      startTime: utcHourToday(14),
      endTime: utcHourToday(15),
    });

    const first = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${user.token}`);
    expect(first.status).toBe(200);
    const byName = Object.fromEntries(first.body.events.map((event) => [event.name, event]));
    expect(byName.Louvre.weather).toEqual({
      feelsLike: 72,
      unit: 'f',
      condition: 'partlyCloudy',
      isNight: false,
      wind: 'lightBreeze',
    });
    expect(byName.Dinner.weather).toEqual({
      feelsLike: 64,
      unit: 'f',
      condition: 'clear',
      isNight: true,
      wind: 'gusty',
    });
    expect(byName['Dawn walk'].weather).toMatchObject({
      feelsLike: 50,
      condition: 'cloudy',
      isNight: true,
      wind: 'still',
    });
    expect(byName.Museum.weather).toMatchObject({
      feelsLike: 72,
      condition: 'partlyCloudy',
      isNight: false,
    });
    expect(byName.Note.weather).toBeUndefined();
    expect(first.body.grouped['1'].find((event) => event.name === 'Louvre').weather.feelsLike).toBe(72);
    expect(meteoCalls()).toHaveLength(4);
    expect(geocodeCalls()).toHaveLength(1);
    const forecastUrl = String(meteoCalls()[0][0]);
    expect(forecastUrl).toContain('apparent_temperature');
    expect(forecastUrl).toContain('weather_code');
    expect(forecastUrl).toContain('wind_speed_10m');
    expect(forecastUrl).toContain('wind_gusts_10m');
    expect(forecastUrl).toContain('sunset');

    const second = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${user.token}`);
    expect(second.status).toBe(200);
    expect(meteoCalls()).toHaveLength(4);
    expect(geocodeCalls()).toHaveLength(1);
  });

  test('uses Celsius for a user who prefers it and rejects any other unit', async () => {
    const user = await registerAndLogin('ada-celsius@example.com');
    const planId = await createPlan(user.token);
    await createActivity(user.token, planId, {
      name: 'Louvre',
      startTime: utcHourToday(14),
      endTime: utcHourToday(16),
      latitude: 48.86,
      longitude: 2.34,
    });
    const bad = await request(app)
      .patch(`/api/auth/users/${user.userId}`)
      .set('Authorization', `Bearer ${user.token}`)
      .send({ temperatureUnit: 'k' });
    expect(bad.status).toBe(400);
    const saved = await request(app)
      .patch(`/api/auth/users/${user.userId}`)
      .set('Authorization', `Bearer ${user.token}`)
      .send({ temperatureUnit: 'c' });
    expect(saved.status).toBe(200);
    expect(saved.body.user.temperatureUnit).toBe('c');

    const itinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${user.token}`);
    expect(itinerary.status).toBe(200);
    expect(itinerary.body.events[0].weather).toMatchObject({
      feelsLike: 22,
      unit: 'c',
    });
  });

  test('a located activity more than 14 days out does not call Open-Meteo', async () => {
    const user = await registerAndLogin('ada-far@example.com');
    const planId = await createPlan(user.token);
    const far = new Date(Date.now() + 15 * 24 * 60 * 60 * 1000).toISOString();
    await createActivity(user.token, planId, {
      name: 'Later',
      startTime: far,
      endTime: far,
      latitude: 48.86,
      longitude: 2.34,
    });
    await createActivity(user.token, planId, {
      name: 'Far place',
      startTime: far,
      endTime: far,
      googlePlaceId: 'ChIJfar',
    });
    await createActivity(user.token, planId, {
      name: 'Note',
      startTime: far,
      endTime: far,
    });

    const itinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${user.token}`);
    expect(itinerary.status).toBe(200);
    const byName = Object.fromEntries(itinerary.body.events.map((event) => [event.name, event]));
    expect(byName.Later.weather).toEqual({ available: false, reason: 'tooFar' });
    expect(byName['Far place'].weather).toEqual({ available: false, reason: 'tooFar' });
    expect(byName.Note.weather).toBeUndefined();
    expect(meteoCalls()).toHaveLength(0);
    expect(geocodeCalls()).toHaveLength(0);
  });

  test('a located activity before today does not call Open-Meteo', async () => {
    const user = await registerAndLogin('ada-past@example.com');
    const planId = await createPlan(user.token, 'America/New_York');
    const now = DateTime.now().setZone('America/New_York');
    const yesterday = now.minus({ days: 1 }).set({
      hour: 14, minute: 0, second: 0, millisecond: 0,
    });
    const today = now.set({ hour: 14, minute: 0, second: 0, millisecond: 0 });
    await createActivity(user.token, planId, {
      name: 'Yesterday',
      startTime: yesterday.toUTC().toISO(),
      endTime: yesterday.plus({ hours: 2 }).toUTC().toISO(),
      latitude: 40.75,
      longitude: -73.99,
    });
    await createActivity(user.token, planId, {
      name: 'Yesterday place',
      startTime: yesterday.toUTC().toISO(),
      endTime: yesterday.plus({ hours: 1 }).toUTC().toISO(),
      googlePlaceId: 'ChIJpast',
    });
    await createActivity(user.token, planId, {
      name: 'Old note',
      startTime: yesterday.toUTC().toISO(),
      endTime: yesterday.plus({ hours: 1 }).toUTC().toISO(),
    });
    await createActivity(user.token, planId, {
      name: 'Today',
      startTime: today.toUTC().toISO(),
      endTime: today.plus({ hours: 2 }).toUTC().toISO(),
      latitude: 40.75,
      longitude: -73.99,
    });

    const itinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${user.token}`);
    expect(itinerary.status).toBe(200);
    const byName = Object.fromEntries(itinerary.body.events.map((event) => [event.name, event]));
    expect(byName.Yesterday.weather).toEqual({ available: false, reason: 'past' });
    expect(byName['Yesterday place'].weather).toEqual({ available: false, reason: 'past' });
    expect(byName['Old note'].weather).toBeUndefined();
    expect(byName.Today.weather).toMatchObject({
      feelsLike: 72,
      unit: 'f',
      condition: 'partlyCloudy',
      isNight: false,
    });
    expect(meteoCalls()).toHaveLength(1);
    expect(geocodeCalls()).toHaveLength(0);
  });

  test('leaves weather off when the forecast fails', async () => {
    getSpy.mockImplementation(async () => ({ status: 500, data: {} }));
    const user = await registerAndLogin('ada-miss@example.com');
    const planId = await createPlan(user.token);
    await createActivity(user.token, planId, {
      name: 'Louvre',
      startTime: utcHourToday(14),
      endTime: utcHourToday(16),
      latitude: 48.86,
      longitude: 2.34,
    });
    const itinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${user.token}`);
    expect(itinerary.status).toBe(200);
    expect(itinerary.body.events[0].weather).toBeUndefined();
  });
});
