jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

jest.mock('../utils/flightPath', () => {
  const actual = jest.requireActual('../utils/flightPath');
  return {
    ...actual,
    fetchFlightPathPng: jest.fn(),
  };
});

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const { Event } = require('../models/Event');
const { fetchFlightPathPng } = require('../utils/flightPath');

jest.setTimeout(30000);

const PNG = Buffer.from([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d,
]);

let mongo;

async function registerAndLogin({ firstName, lastName, email }) {
  await allowRegister(email);
  const registerRes = await request(app)
    .post('/api/auth/register')
    .send({ firstName, lastName, email, password: 'password1', termsAccepted: true });
  await clearRegisterInvite(email);
  expect(registerRes.status).toBe(201);
  const loginRes = await request(app)
    .post('/api/auth/login')
    .send({ email, password: 'password1' });
  expect(loginRes.status).toBe(200);
  return {
    token: loginRes.body.token,
    userId: loginRes.body.user._id,
  };
}

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'trip',
      name: 'Denver',
      destination: 'Denver',
      timeZone: 'UTC',
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

afterEach(async () => {
  fetchFlightPathPng.mockReset();
  const db = mongoose.connection.db;
  await Promise.all([
    User.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    Event.deleteMany({}),
    db.collection('events').deleteMany({}),
    db.collection('activities').deleteMany({}),
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('GET /api/plans/:planId/flight-map', () => {
  test('no token is 401', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-flight-map@example.com',
    });
    const planId = await createPlan(ada.token);
    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .query({ stop: ['ATL', 'DEN'] });
    expect(res.status).toBe(401);
    expect(fetchFlightPathPng).not.toHaveBeenCalled();
  });

  test('fewer than two stops is 400', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-flight-map@example.com',
    });
    const planId = await createPlan(ada.token);
    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${ada.token}`)
      .query({ stop: 'ATL' });
    expect(res.status).toBe(400);
    expect(res.body.msg).toBe('Need at least two airports');
    expect(fetchFlightPathPng).not.toHaveBeenCalled();
  });

  test('a guest gets one PNG for a multi-leg flight', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-flight-map@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-flight-map@example.com',
    });
    const planId = await createPlan(ada.token);
    await PlanUser.create({ planId, userId: grace.userId, role: 'Guest' });
    await mongoose.connection.db.collection('activities').insertOne({
      planId,
      type: 'flight',
      name: 'Outbound',
      ownerId: ada.userId,
      legs: [
        { originCode: 'ATL', destinationCode: 'DEN' },
        { originCode: 'DEN', destinationCode: 'SEA' },
      ],
    });
    fetchFlightPathPng.mockResolvedValue({
      status: 200,
      png: PNG,
      contentType: 'image/png',
    });

    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${grace.token}`)
      .query({ stop: ['ATL', 'DEN', 'SEA'] });
    expect(res.status).toBe(200);
    expect(res.headers['content-type']).toMatch(/image\/png/);
    expect(Buffer.from(res.body).equals(PNG)).toBe(true);
    expect(fetchFlightPathPng).toHaveBeenCalledTimes(1);
    const passed = fetchFlightPathPng.mock.calls[0][0];
    expect(passed.map((stop) => stop.key)).toEqual(['ATL', 'DEN', 'SEA']);
  });

  test('a one-leg flight stored without a legs array still matches', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-flight-map@example.com',
    });
    const planId = await createPlan(ada.token);
    await mongoose.connection.db.collection('activities').insertOne({
      planId,
      type: 'flight',
      name: 'Nonstop',
      ownerId: ada.userId,
      originCode: 'ATL',
      destinationCode: 'DEN',
    });
    fetchFlightPathPng.mockResolvedValue({
      status: 200,
      png: PNG,
      contentType: 'image/png',
    });

    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${ada.token}`)
      .query({ stop: ['atl', 'den'] });
    expect(res.status).toBe(200);
    expect(fetchFlightPathPng.mock.calls[0][0].map((stop) => stop.key)).toEqual(['ATL', 'DEN']);
  });

  test('a dining activity and a train are not a flight path', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-flight-map@example.com',
    });
    const planId = await createPlan(ada.token);
    await mongoose.connection.db.collection('activities').insertMany([
      {
        planId,
        type: 'dining',
        name: 'Dinner',
        ownerId: ada.userId,
        originCode: 'ATL',
        destinationCode: 'DEN',
      },
      {
        planId,
        type: 'train_ferry',
        name: 'Rail',
        ownerId: ada.userId,
        legs: [{ originCode: 'ATL', destinationCode: 'DEN' }],
      },
    ]);

    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${ada.token}`)
      .query({ stop: ['ATL', 'DEN'] });
    expect(res.status).toBe(404);
    expect(res.body.msg).toBe('Flight path not on an activity');
    expect(fetchFlightPathPng).not.toHaveBeenCalled();
  });

  test('a guest gets a geodesic PNG for a boating place pair', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-flight-map@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-flight-map@example.com',
    });
    const planId = await createPlan(ada.token);
    await PlanUser.create({ planId, userId: grace.userId, role: 'Guest' });
    await mongoose.connection.db.collection('activities').insertMany([
      {
        planId,
        type: 'boating',
        name: 'Harbor',
        ownerId: ada.userId,
        originGooglePlaceId: 'place-miami',
        destinationGooglePlaceId: 'place-nassau',
      },
      {
        planId,
        type: 'train_ferry',
        name: 'Rail',
        ownerId: ada.userId,
        originGooglePlaceId: 'place-rail-a',
        destinationGooglePlaceId: 'place-rail-b',
      },
    ]);
    fetchFlightPathPng.mockResolvedValue({
      status: 200,
      png: PNG,
      contentType: 'image/png',
    });

    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${grace.token}`)
      .query({ stop: ['place:place-miami', 'place:place-nassau'] });
    expect(res.status).toBe(200);
    expect(res.headers['content-type']).toMatch(/image\/png/);
    expect(fetchFlightPathPng).toHaveBeenCalledTimes(1);
    expect(fetchFlightPathPng.mock.calls[0][0].map((stop) => stop.key)).toEqual([
      'place:place-miami',
      'place:place-nassau',
    ]);
    expect(fetchFlightPathPng.mock.calls[0][0].map((stop) => stop.kind)).toEqual([
      'place',
      'place',
    ]);

    fetchFlightPathPng.mockClear();
    const missing = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${grace.token}`)
      .query({ stop: ['place:place-miami', 'place:somewhere-else'] });
    expect(missing.status).toBe(404);
    expect(fetchFlightPathPng).not.toHaveBeenCalled();

    const train = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${ada.token}`)
      .query({ stop: ['place:place-rail-a', 'place:place-rail-b'] });
    expect(train.status).toBe(404);
    expect(fetchFlightPathPng).not.toHaveBeenCalled();
  });

  test('a guest gets a geodesic PNG for a ferry place pair', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-ferry-map@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-ferry-map@example.com',
    });
    const planId = await createPlan(ada.token);
    await PlanUser.create({ planId, userId: grace.userId, role: 'Guest' });
    await mongoose.connection.db.collection('activities').insertOne({
      planId,
      type: 'ferry',
      name: 'Crossing',
      ownerId: ada.userId,
      originGooglePlaceId: 'place-pier',
      destinationGooglePlaceId: 'place-island',
    });
    fetchFlightPathPng.mockResolvedValue({
      status: 200,
      png: PNG,
      contentType: 'image/png',
    });

    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${grace.token}`)
      .query({ stop: ['place:place-pier', 'place:place-island'] });
    expect(res.status).toBe(200);
    expect(res.headers['content-type']).toMatch(/image\/png/);
    expect(fetchFlightPathPng.mock.calls[0][0].map((stop) => stop.kind)).toEqual([
      'place',
      'place',
    ]);
  });

  test('a non-member is 404', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-flight-map@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-flight-map@example.com',
    });
    const planId = await createPlan(ada.token);
    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${grace.token}`)
      .query({ stop: ['ATL', 'DEN'] });
    expect(res.status).toBe(404);
    expect(res.body.msg).toBe('Membership not found');
    expect(fetchFlightPathPng).not.toHaveBeenCalled();
  });

  test('forwards 503 when Google Maps is not configured', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-flight-map@example.com',
    });
    const planId = await createPlan(ada.token);
    await mongoose.connection.db.collection('activities').insertOne({
      planId,
      type: 'flight',
      name: 'Nonstop',
      ownerId: ada.userId,
      legs: [{ originCode: 'ATL', destinationCode: 'DEN' }],
    });
    fetchFlightPathPng.mockResolvedValue({
      status: 503,
      msg: 'Google Maps is not configured',
    });
    const res = await request(app)
      .get(`/api/plans/${planId}/flight-map`)
      .set('Authorization', `Bearer ${ada.token}`)
      .query({ stop: ['ATL', 'DEN'] });
    expect(res.status).toBe(503);
    expect(res.body.msg).toBe('Google Maps is not configured');
  });
});
