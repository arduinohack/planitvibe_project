jest.mock('axios', () => ({
  post: jest.fn(),
  get: jest.fn(),
}));

jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const axios = require('axios');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const { Event } = require('../models/Event');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const { getBalance } = require('../utils/aiCredits');
const { ROUTE_URL, ferryTransitDuration } = require('../utils/ferryRoute');

jest.setTimeout(30000);

let mongo;
const previousKey = process.env.GOOGLE_MAPS_API_KEY;
const MAP_KEY = 'test-maps-key';

async function registerAndLogin(email) {
  await allowRegister(email);
  const registerRes = await request(app)
    .post('/api/auth/register')
    .send({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email,
      password: 'password1',
      termsAccepted: true,
    });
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
      name: 'Harbor',
      destination: 'Island',
      startDate: '2026-08-01T00:00:00.000Z',
      endDate: '2026-08-10T00:00:00.000Z',
      timeZone: 'UTC',
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

async function setCredits(userId, amount) {
  await User.updateOne(
    { _id: userId },
    { $set: { aiCredits: amount, monthlyCredits: amount, purchasedCredits: 0 } },
  );
}

function ferryPayload(seconds, vehicle) {
  return {
    status: 200,
    data: {
      routes: [
        {
          duration: `${seconds}s`,
          legs: [{
            steps: [{
              transitDetails: {
                transitLine: { vehicle: { type: vehicle } },
              },
            }],
          }],
        },
      ],
    },
  };
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

afterEach(async () => {
  axios.post.mockReset();
  if (previousKey == null) delete process.env.GOOGLE_MAPS_API_KEY;
  else process.env.GOOGLE_MAPS_API_KEY = previousKey;
  await Promise.all([
    User.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    Event.deleteMany({}),
  ]);
});

afterAll(async () => {
  if (previousKey == null) delete process.env.GOOGLE_MAPS_API_KEY;
  else process.env.GOOGLE_MAPS_API_KEY = previousKey;
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('ferry create', () => {
  test('copies the previous destination Place ID and starts at duration 0', async () => {
    const ada = await registerAndLogin('ferry-copy@example.com');
    const planId = await createPlan(ada.token);
    const prior = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Dock',
        type: 'shuttle',
        planId,
        startTime: '2026-08-01T10:00:00.000Z',
        endTime: '2026-08-01T11:30:00.000Z',
        destination: 'Pier 52',
        destinationGooglePlaceId: 'place-pier',
        googlePlaceId: 'place-should-not-copy',
        location: 'Marina',
      });
    expect(prior.status).toBe(201);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Crossing',
        type: 'ferry',
        planId,
        insertAfter: prior.body._id,
      });

    expect(created.status).toBe(201);
    expect(created.body.originGooglePlaceId).toBe('place-pier');
    expect(created.body.origin).toBe('Pier 52');
    expect(created.body.destinationGooglePlaceId || '').toBe('');
    expect(created.body.destination || '').toBe('');
    expect(created.body.durationMinutes).toBe(0);
    expect(new Date(created.body.startTime).toISOString()).toBe('2026-08-01T11:30:00.000Z');
    expect(new Date(created.body.endTime).toISOString()).toBe('2026-08-01T11:30:00.000Z');
    expect(created.body.serviceProvider == null || created.body.serviceProvider === '').toBe(true);
  });

  test('leaves the origin empty when the previous activity has no destination Place ID', async () => {
    const ada = await registerAndLogin('ferry-empty@example.com');
    const planId = await createPlan(ada.token);
    const prior = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Lunch',
        type: 'dining',
        planId,
        startTime: '2026-08-01T12:00:00.000Z',
        endTime: '2026-08-01T13:00:00.000Z',
        location: 'Cafe',
        googlePlaceId: 'place-cafe',
      });
    expect(prior.status).toBe(201);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Crossing',
        type: 'ferry',
        planId,
        insertAfter: prior.body._id,
      });

    expect(created.status).toBe(201);
    expect(created.body.originGooglePlaceId || '').toBe('');
    expect(created.body.origin || '').toBe('');
    expect(created.body.durationMinutes).toBe(0);
  });

  test('keeps a sent duration and does not replace a typed origin', async () => {
    const ada = await registerAndLogin('ferry-keep@example.com');
    const planId = await createPlan(ada.token);
    const prior = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Dock',
        type: 'shuttle',
        planId,
        startTime: '2026-08-01T10:00:00.000Z',
        endTime: '2026-08-01T10:30:00.000Z',
        destination: 'Pier 52',
        destinationGooglePlaceId: 'place-pier',
      });
    expect(prior.status).toBe(201);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Crossing',
        type: 'ferry',
        planId,
        insertAfter: prior.body._id,
        startTime: '2026-08-01T10:30:00.000Z',
        durationMinutes: 90,
        origin: 'Custom dock',
      });

    expect(created.status).toBe(201);
    expect(created.body.origin).toBe('Custom dock');
    expect(created.body.originGooglePlaceId || '').toBe('');
    expect(created.body.durationMinutes).toBe(90);
    expect(new Date(created.body.endTime).toISOString()).toBe('2026-08-01T12:00:00.000Z');
  });
});

describe('ferry transit duration', () => {
  test('a ferry route sets the duration and deducts 0.5 credits', async () => {
    const ada = await registerAndLogin('ferry-route@example.com');
    await createPlan(ada.token);
    await setCredits(ada.userId, 2);
    process.env.GOOGLE_MAPS_API_KEY = MAP_KEY;
    axios.post.mockResolvedValue({
      status: 200,
      data: {
        routes: [
          {
            duration: '600s',
            legs: [{
              steps: [{
                transitDetails: {
                  transitLine: { vehicle: { type: 'BUS' } },
                },
              }],
            }],
          },
          {
            duration: '5400s',
            legs: [{
              steps: [{
                transitDetails: {
                  transitLine: { vehicle: { type: 'FERRY' } },
                },
              }],
            }],
          },
        ],
      },
    });

    const res = await request(app)
      .post('/api/places/ferry-duration')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        originGooglePlaceId: 'place-pier',
        destinationGooglePlaceId: 'place-island',
        departureTime: '2026-08-01T11:30:00.000Z',
      });

    expect(res.status).toBe(200);
    expect(res.body.durationMinutes).toBe(90);
    expect(res.body.noRoute).toBe(false);
    expect(await getBalance(ada.userId)).toBe(1.5);
    expect(axios.post).toHaveBeenCalledTimes(1);
    const [url, body, options] = axios.post.mock.calls[0];
    expect(url).toBe(ROUTE_URL);
    expect(body.travelMode).toBe('TRANSIT');
    expect(body.origin).toEqual({ placeId: 'place-pier' });
    expect(body.destination).toEqual({ placeId: 'place-island' });
    expect(body.departureTime).toBe('2026-08-01T11:30:00.000Z');
    expect(body.transitPreferences).toBeUndefined();
    expect(options.headers['X-Goog-FieldMask']).toContain('routes.duration');
    expect(options.headers['X-Goog-Api-Key']).toBe(MAP_KEY);
  });

  test('no ferry route or an error leaves duration 0 and does not deduct', async () => {
    const ada = await registerAndLogin('ferry-miss@example.com');
    await createPlan(ada.token);
    await setCredits(ada.userId, 2);
    process.env.GOOGLE_MAPS_API_KEY = MAP_KEY;
    axios.post.mockResolvedValue(ferryPayload(1800, 'BUS'));

    const missed = await request(app)
      .post('/api/places/ferry-duration')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        originGooglePlaceId: 'place-pier',
        destinationGooglePlaceId: 'place-island',
        departureTime: '2026-08-01T11:30:00.000Z',
      });
    expect(missed.status).toBe(200);
    expect(missed.body.durationMinutes).toBe(0);
    expect(missed.body.noRoute).toBe(true);
    expect(await getBalance(ada.userId)).toBe(2);

    axios.post.mockRejectedValue(new Error(`network down ${MAP_KEY}`));
    const failed = await request(app)
      .post('/api/places/ferry-duration')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        originGooglePlaceId: 'place-pier',
        destinationGooglePlaceId: 'place-island',
        departureTime: '2026-08-01T11:30:00.000Z',
      });
    expect(failed.status).toBe(200);
    expect(failed.body.durationMinutes).toBe(0);
    expect(failed.body.noRoute).toBe(true);
    expect(JSON.stringify(failed.body)).not.toContain(MAP_KEY);
    expect(await getBalance(ada.userId)).toBe(2);
  });

  test('the same Place ID twice and a short balance do not call Google', async () => {
    const ada = await registerAndLogin('ferry-skip@example.com');
    // Creating a plan starts the trial and grants credits. Zero them so the
    // different Place IDs hit the short-balance path.
    await createPlan(ada.token);
    await setCredits(ada.userId, 0);
    process.env.GOOGLE_MAPS_API_KEY = MAP_KEY;
    const same = await request(app)
      .post('/api/places/ferry-duration')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        originGooglePlaceId: 'place-pier',
        destinationGooglePlaceId: 'place-pier',
        departureTime: '2026-08-01T11:30:00.000Z',
      });
    expect(same.status).toBe(200);
    expect(same.body.durationMinutes).toBe(0);
    expect(axios.post).not.toHaveBeenCalled();

    const broke = await request(app)
      .post('/api/places/ferry-duration')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        originGooglePlaceId: 'place-pier',
        destinationGooglePlaceId: 'place-island',
        departureTime: '2026-08-01T11:30:00.000Z',
      });
    expect(broke.status).toBe(402);
    expect(axios.post).not.toHaveBeenCalled();
    expect(await getBalance(ada.userId)).toBe(0);
  });

  test('a user-owned key returns the duration and does not deduct', async () => {
    const ada = await registerAndLogin('ferry-own@example.com');
    await setCredits(ada.userId, 2);
    process.env.GOOGLE_MAPS_API_KEY = MAP_KEY;
    const result = await ferryTransitDuration({
      userId: ada.userId,
      originPlaceId: 'place-pier',
      destinationPlaceId: 'place-island',
      departureTime: '2026-08-01T11:30:00.000Z',
      aiClient: { source: 'user', apiKey: 'owned-key', supported: true },
      post: async () => ({ status: 200, body: ferryPayload(3600, 'FERRY').data }),
    });
    expect(result.status).toBe(200);
    expect(result.durationMinutes).toBe(60);
    expect(result.noRoute).toBe(false);
    expect(await getBalance(ada.userId)).toBe(2);
    expect(axios.post).not.toHaveBeenCalled();
  });
});
