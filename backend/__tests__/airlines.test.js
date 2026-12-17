jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const Airline = require('../models/Airline');
const AirlineImport = require('../models/AirlineImport');
const { Event } = require('../models/Event');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const User = require('../models/User');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const {
  airlineNameForFlight,
  airlinesFromOpenFlights,
  normalizeFlightNumber,
  upsertAirlines,
} = require('../utils/airlines');
const {
  importIsDue,
  recordAirlineImport,
  runScheduledAirlineImport,
  WEEK_MS,
} = require('../utils/airlineImport');

jest.setTimeout(30000);

let mongo;

const DAT = [
  '429,"Delta Air Lines","DL","DL","DAL","DELTA","United States","Y"',
  '5209,"United Airlines",\\N,"UA","UAL","UNITED","United States","Y"',
  '1,"Private flight",\\N,"-","N/A","","","Y"',
  '900,"Old Delta",\\N,"DL","OLD","OLD","United States","N"',
].join('\n');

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
  return { token: loginRes.body.token, userId: loginRes.body.user._id };
}

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({ type: 'trip', name: 'Paris', destination: 'Paris', timeZone: 'UTC' });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

afterEach(async () => {
  await Promise.all([
    Airline.deleteMany({}),
    AirlineImport.deleteMany({}),
    Event.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    User.deleteMany({}),
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('airline import', () => {
  test('OpenFlights rows keep an active airline and an upsert can be run again', async () => {
    const rows = airlinesFromOpenFlights(DAT);
    expect(rows).toEqual([
      {
        key: 'iata:DL',
        iata: 'DL',
        icao: 'DAL',
        name: 'Delta Air Lines',
        country: 'United States',
        active: true,
      },
      {
        key: 'iata:UA',
        iata: 'UA',
        icao: 'UAL',
        name: 'United Airlines',
        country: 'United States',
        active: true,
      },
    ]);
    expect(airlineNameForFlight(rows, 'DL1234')).toBe('Delta Air Lines');
    expect(airlineNameForFlight(rows, 'UAL456')).toBe('United Airlines');
    expect(airlineNameForFlight(rows, 'ZZ999')).toBe('');
    expect(normalizeFlightNumber('dl 1234')).toEqual({ number: 'DL1234' });
    expect(normalizeFlightNumber('nope').error).toBe('Flight number must look like DL1234');

    const first = await upsertAirlines(Airline, rows);
    expect(first).toEqual({ inserted: 2, updated: 0, skipped: 0 });
    const again = await upsertAirlines(Airline, rows);
    expect(again).toEqual({ inserted: 0, updated: 0, skipped: 0 });
    const renamed = await upsertAirlines(Airline, [
      { iata: 'dl', icao: 'DAL', name: 'Delta', country: 'United States', active: true },
    ]);
    expect(renamed).toEqual({ inserted: 0, updated: 1, skipped: 0 });
    const stored = await Airline.findOne({ iata: 'DL' }).lean();
    expect(stored.name).toBe('Delta');
  });

  test('a success is logged and a fresh list waits a week', async () => {
    const now = new Date('2026-12-11T12:00:00.000Z');
    expect(importIsDue(null, now)).toBe(true);
    expect(importIsDue(new Date(now.getTime() - WEEK_MS + 1000), now)).toBe(false);

    const first = await runScheduledAirlineImport(async () => airlinesFromOpenFlights(DAT));
    expect(first.ran).toBe(true);
    expect(first.inserted).toBe(2);
    const logged = await AirlineImport.find({}).lean();
    expect(logged).toHaveLength(1);
    expect(logged[0].status).toBe('ok');
    expect(logged[0].source).toBe('schedule');

    let calls = 0;
    const again = await runScheduledAirlineImport(async () => {
      calls += 1;
      return airlinesFromOpenFlights(DAT);
    });
    expect(again).toEqual(expect.objectContaining({ ran: false, reason: 'fresh' }));
    expect(calls).toBe(0);
  });
});

describe('flight numbers', () => {
  test('a flight number is stored and a bad one is rejected', async () => {
    const ada = await registerAndLogin('ada-flight-no@example.com');
    const planId = await createPlan(ada.token);
    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'DL 961',
        type: 'flight',
        planId,
        startTime: '2026-07-02T12:00:00.000Z',
        endTime: '2026-07-02T15:00:00.000Z',
        originTimeZone: 'America/New_York',
        destinationTimeZone: 'America/New_York',
        legs: [{
          origin: 'Atlanta',
          destination: 'New York',
          flightNumber: 'dl 1234',
          departure: '2026-07-02T12:00:00.000Z',
          arrival: '2026-07-02T15:00:00.000Z',
        }],
      });
    expect(created.status).toBe(201);
    expect(created.body.legs[0].flightNumber).toBe('DL1234');

    const invalid = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ legs: [{ flightNumber: 'nope' }] });
    expect(invalid.status).toBe(400);
    expect(invalid.body.message).toBe('Flight number must look like DL1234');

    const hotel = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ type: 'lodging' });
    expect(hotel.status).toBe(200);
    expect(hotel.body.legs).toEqual([]);
  });

  test('a confirmation paste keeps the flight number and saves nothing', async () => {
    const ada = await registerAndLogin('ada-flight-paste@example.com');
    await createPlan(ada.token);
    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'flight',
        text: [
          'Flight: DL 1234',
          'From: ATL',
          'To: LGA',
          'Departure: 2026-07-02 08:15',
          'Arrival: 2026-07-02 11:40',
        ].join('\n'),
      });
    expect(parsed.status).toBe(200);
    expect(parsed.body.flightNumber).toBe('DL1234');
    expect(await Event.countDocuments({})).toBe(0);
  });
});

describe('GET /api/airlines and admin import history', () => {
  test('the list is cached with an etag and an admin sees the import', async () => {
    await recordAirlineImport({
      source: 'script',
      loadRows: async () => airlinesFromOpenFlights(DAT),
    });
    const ada = await registerAndLogin('ada-airlines@example.com');
    const sam = await registerAndLogin('sam-airlines@example.com');
    await User.updateOne({ _id: ada.userId }, { $set: { role: 'admin' } });

    const missing = await request(app).get('/api/airlines');
    expect(missing.status).toBe(401);

    const listed = await request(app)
      .get('/api/airlines')
      .set('Authorization', `Bearer ${sam.token}`);
    expect(listed.status).toBe(200);
    expect(listed.body.airlines.map((row) => row.iata)).toEqual(['DL', 'UA']);
    expect(listed.headers.etag).toBe(listed.body.version);
    const cached = await request(app)
      .get('/api/airlines')
      .set('Authorization', `Bearer ${sam.token}`)
      .set('If-None-Match', listed.body.version);
    expect(cached.status).toBe(304);

    const forbidden = await request(app)
      .get('/api/admin/airline-imports')
      .set('Authorization', `Bearer ${sam.token}`);
    expect(forbidden.status).toBe(403);

    const history = await request(app)
      .get('/api/admin/airline-imports')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(history.status).toBe(200);
    expect(history.body.imports).toHaveLength(1);
    expect(history.body.imports[0]).toEqual(expect.objectContaining({
      status: 'ok',
      source: 'script',
      inserted: 2,
    }));
    expect(new Date(history.body.nextDueAt).getTime())
      .toBe(new Date(history.body.lastSuccessAt).getTime() + WEEK_MS);
  });
});
