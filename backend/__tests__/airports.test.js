jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const Airport = require('../models/Airport');
const { Event } = require('../models/Event');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const User = require('../models/User');
const {
  airportsFromOurAirportsCsv,
  applyParsedAirportCodes,
  fillAirportName,
  upsertAirports,
} = require('../utils/airports');

jest.setTimeout(30000);

let mongo;

const CSV = [
  'id,ident,type,name,municipality,iata_code',
  '1,KATL,large_airport,"Hartsfield-Jackson Atlanta International Airport",Atlanta,ATL',
  '2,KXYZ,small_airport,No Code,Nowhere,',
  '3,KJFK,large_airport,"John F. Kennedy International Airport","New York",jfk',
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
    Airport.deleteMany({}),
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

describe('airport import', () => {
  test('a csv keeps IATA rows and an upsert can be run again', async () => {
    const rows = airportsFromOurAirportsCsv(CSV);
    expect(rows).toEqual([
      {
        code: 'ATL',
        name: 'Hartsfield-Jackson Atlanta International Airport',
        city: 'Atlanta',
      },
      {
        code: 'JFK',
        name: 'John F. Kennedy International Airport',
        city: 'New York',
      },
    ]);

    const first = await upsertAirports(Airport, rows);
    expect(first).toEqual({ inserted: 2, updated: 0, skipped: 0 });

    const again = await upsertAirports(Airport, rows);
    expect(again).toEqual({ inserted: 0, updated: 0, skipped: 0 });

    await Airport.updateOne({ code: 'ATL' }, { $set: { googlePlaceId: 'place-atl' } });
    const renamed = await upsertAirports(Airport, [
      { code: 'atl', name: 'Hartsfield-Jackson Atlanta', city: 'Atlanta' },
      { iata_code: 'ZZ', name: 'Too short', city: 'Nowhere' },
    ]);
    expect(renamed).toEqual({ inserted: 0, updated: 1, skipped: 1 });
    const stored = await Airport.findOne({ code: 'ATL' }).lean();
    expect(stored.name).toBe('Hartsfield-Jackson Atlanta');
    expect(stored.city).toBe('Atlanta');
    expect(stored.googlePlaceId).toBe('place-atl');
  });

  test('a known code fills the airport name', () => {
    const airports = [{
      code: 'ATL',
      name: 'Hartsfield-Jackson Atlanta',
      city: 'Atlanta',
    }];
    expect(fillAirportName(airports, 'atl')).toEqual({
      code: 'ATL',
      name: 'Hartsfield-Jackson Atlanta',
      city: 'Atlanta',
    });
    expect(fillAirportName(airports, 'AT').error).toBe('Airport code must be 3 letters');
    const pasted = applyParsedAirportCodes({
      origin: 'ATL – Hartsfield-Jackson Atlanta',
      destination: 'LGA',
    }, airports);
    expect(pasted.originCode).toBe('ATL');
    expect(pasted.origin).toBe('Hartsfield-Jackson Atlanta');
    expect(pasted.destinationCode).toBe('LGA');
    expect(pasted.destination).toBe('LGA');
  });
});

describe('GET /api/airports', () => {
  test('no token is 401 and a match returns 304', async () => {
    const ada = await registerAndLogin('ada-airports@example.com');
    await Airport.create([
      { code: 'ATL', name: 'Hartsfield-Jackson Atlanta', city: 'Atlanta' },
      { code: 'LGA', name: 'LaGuardia', city: 'New York' },
    ]);

    const missing = await request(app).get('/api/airports');
    expect(missing.status).toBe(401);

    const listed = await request(app)
      .get('/api/airports')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(listed.status).toBe(200);
    expect(listed.body.airports).toEqual([
      { code: 'ATL', name: 'Hartsfield-Jackson Atlanta', city: 'Atlanta' },
      { code: 'LGA', name: 'LaGuardia', city: 'New York' },
    ]);
    expect(listed.headers.etag).toBe(listed.body.version);

    const cached = await request(app)
      .get('/api/airports')
      .set('Authorization', `Bearer ${ada.token}`)
      .set('If-None-Match', listed.body.version);
    expect(cached.status).toBe(304);
  });
});

describe('PUT /api/airports/:code', () => {
  test('an editor stores a Place ID and the next reader sees it', async () => {
    const ada = await registerAndLogin('ada-place@example.com');
    const planId = await createPlan(ada.token);
    await Airport.create({
      code: 'JFK',
      name: 'John F Kennedy',
      city: 'New York',
    });

    const missing = await request(app)
      .put('/api/airports/JFK')
      .send({ googlePlaceId: 'place-jfk' });
    expect(missing.status).toBe(401);

    const guest = await registerAndLogin('gus-place@example.com');
    await PlanUser.create({
      planId,
      userId: String(guest.userId),
      role: 'Guest',
    });
    const denied = await request(app)
      .put('/api/airports/JFK')
      .set('Authorization', `Bearer ${guest.token}`)
      .send({ googlePlaceId: 'place-jfk' });
    expect(denied.status).toBe(403);

    const stranger = await registerAndLogin('no-plan-place@example.com');
    const noPlan = await request(app)
      .put('/api/airports/JFK')
      .set('Authorization', `Bearer ${stranger.token}`)
      .send({ googlePlaceId: 'place-jfk' });
    expect(noPlan.status).toBe(403);

    const badCode = await request(app)
      .put('/api/airports/AT')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ googlePlaceId: 'place-jfk' });
    expect(badCode.status).toBe(400);
    expect(badCode.body.message).toBe('Airport code must be 3 letters');

    const empty = await request(app)
      .put('/api/airports/JFK')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ googlePlaceId: '  ' });
    expect(empty.status).toBe(400);

    const unknown = await request(app)
      .put('/api/airports/ZZZ')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ googlePlaceId: 'place-zzz' });
    expect(unknown.status).toBe(404);

    const before = await request(app)
      .get('/api/airports')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(before.status).toBe(200);
    expect(before.body.airports).toEqual([
      { code: 'JFK', name: 'John F Kennedy', city: 'New York' },
    ]);

    const saved = await request(app)
      .put('/api/airports/jfk')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ googlePlaceId: 'place-jfk', name: 'Renamed' });
    expect(saved.status).toBe(200);
    expect(saved.body).toEqual({
      code: 'JFK',
      name: 'John F Kennedy',
      city: 'New York',
      googlePlaceId: 'place-jfk',
    });

    const bob = await registerAndLogin('bob-place@example.com');
    const seen = await request(app)
      .get('/api/airports')
      .set('Authorization', `Bearer ${bob.token}`);
    expect(seen.status).toBe(200);
    expect(seen.body.airports[0].googlePlaceId).toBe('place-jfk');
    expect(seen.headers.etag).not.toBe(before.body.version);
    const stale = await request(app)
      .get('/api/airports')
      .set('Authorization', `Bearer ${bob.token}`)
      .set('If-None-Match', before.body.version);
    expect(stale.status).toBe(200);

    const bobDenied = await request(app)
      .put('/api/airports/JFK')
      .set('Authorization', `Bearer ${bob.token}`)
      .send({ googlePlaceId: 'place-jfk-2' });
    expect(bobDenied.status).toBe(403);

    await PlanUser.create({
      planId,
      userId: String(bob.userId),
      role: 'Collaborator',
    });
    const replaced = await request(app)
      .put('/api/airports/JFK')
      .set('Authorization', `Bearer ${bob.token}`)
      .send({ googlePlaceId: 'place-jfk-2' });
    expect(replaced.status).toBe(200);
    expect(replaced.body.googlePlaceId).toBe('place-jfk-2');
    expect(replaced.body.name).toBe('John F Kennedy');

    const stored = await Airport.findOne({ code: 'JFK' }).lean();
    expect(stored.googlePlaceId).toBe('place-jfk-2');
    expect(stored.name).toBe('John F Kennedy');
    expect(stored.city).toBe('New York');

    const again = await request(app)
      .get('/api/airports')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(again.body.airports[0].googlePlaceId).toBe('place-jfk-2');
  });
});

describe('flight leg airport codes', () => {
  test('codes are normalized, invalid codes are rejected, and another type clears them', async () => {
    const ada = await registerAndLogin('ada-codes@example.com');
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
          originCode: 'atl',
          destination: 'New York',
          destinationCode: 'lga',
          departure: '2026-07-02T12:00:00.000Z',
          arrival: '2026-07-02T15:00:00.000Z',
        }],
      });
    expect(created.status).toBe(201);
    expect(created.body.legs[0].originCode).toBe('ATL');
    expect(created.body.legs[0].destinationCode).toBe('LGA');
    expect(created.body.legs[0].origin).toBe('Atlanta');

    const invalid = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        legs: [{ originCode: 'AT1', destination: 'New York' }],
      });
    expect(invalid.status).toBe(400);
    expect(invalid.body.message).toBe('Airport code must be 3 letters');

    const hotel = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ type: 'lodging' });
    expect(hotel.status).toBe(200);
    expect(hotel.body.legs).toEqual([]);
    const stored = await Event.findById(created.body._id).lean();
    expect(stored.legs).toEqual([]);
  });

  test('a confirmation paste writes the code and fills the known name', async () => {
    const ada = await registerAndLogin('ada-paste-codes@example.com');
    await createPlan(ada.token);
    await Airport.create({
      code: 'ATL',
      name: 'Hartsfield-Jackson Atlanta',
      city: 'Atlanta',
    });

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'flight',
        text: [
          'From: ATL',
          'To: LGA',
          'Departure: 2026-07-02 08:15',
          'Arrival: 2026-07-02 11:40',
        ].join('\n'),
      });
    expect(parsed.status).toBe(200);
    expect(parsed.body.originCode).toBe('ATL');
    expect(parsed.body.origin).toBe('Hartsfield-Jackson Atlanta');
    expect(parsed.body.destinationCode).toBe('LGA');
    expect(parsed.body.destination).toBe('LGA');
    expect(await Event.countDocuments({})).toBe(0);
  });
});
