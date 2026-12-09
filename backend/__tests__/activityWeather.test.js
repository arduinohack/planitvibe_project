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
  storedPoint,
  windFromSpeed,
} = require('../utils/activityWeather');

jest.setTimeout(30000);

const FORECAST = {
  timezone: 'UTC',
  hourly: {
    time: ['2026-08-02T04:00', '2026-08-02T14:00', '2026-08-02T19:00'],
    apparent_temperature: [10, 22.2, 18],
    weather_code: [3, 2, 0],
    wind_speed_10m: [2, 12, 10],
    wind_gusts_10m: [3, 18, 50],
  },
  daily: {
    time: ['2026-08-02'],
    sunrise: ['2026-08-02T06:00'],
    sunset: ['2026-08-02T20:00'],
  },
};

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
    .send({ firstName: 'Ada', lastName: 'Lovelace', email, password: 'password1' });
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

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
      timeZone: 'UTC',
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
    if (text.includes('open-meteo')) return { status: 200, data: FORECAST };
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
});

describe('itinerary weather', () => {
  test('adds weather for a stored point or a place id and then uses the cache', async () => {
    const user = await registerAndLogin('ada-weather@example.com');
    expect(user.temperatureUnit).toBe('f');
    const planId = await createPlan(user.token);
    await createActivity(user.token, planId, {
      name: 'Louvre',
      startTime: '2026-08-02T14:00:00.000Z',
      endTime: '2026-08-02T16:00:00.000Z',
      latitude: 48.8606,
      longitude: 2.3376,
    });
    await createActivity(user.token, planId, {
      name: 'Dinner',
      startTime: '2026-08-02T19:00:00.000Z',
      endTime: '2026-08-02T21:00:00.000Z',
      latitude: 48.8606,
      longitude: 2.3376,
    });
    await createActivity(user.token, planId, {
      name: 'Dawn walk',
      startTime: '2026-08-02T04:00:00.000Z',
      endTime: '2026-08-02T05:00:00.000Z',
      latitude: 48.8606,
      longitude: 2.3376,
    });
    await createActivity(user.token, planId, {
      name: 'Museum',
      startTime: '2026-08-02T14:30:00.000Z',
      endTime: '2026-08-02T15:00:00.000Z',
      googlePlaceId: 'ChIJtest',
    });
    await createActivity(user.token, planId, {
      name: 'Note',
      startTime: '2026-08-02T14:00:00.000Z',
      endTime: '2026-08-02T15:00:00.000Z',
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
      startTime: '2026-08-02T14:00:00.000Z',
      endTime: '2026-08-02T16:00:00.000Z',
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

  test('leaves weather off when the forecast fails', async () => {
    getSpy.mockImplementation(async () => ({ status: 500, data: {} }));
    const user = await registerAndLogin('ada-miss@example.com');
    const planId = await createPlan(user.token);
    await createActivity(user.token, planId, {
      name: 'Louvre',
      startTime: '2026-08-02T14:00:00.000Z',
      endTime: '2026-08-02T16:00:00.000Z',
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
