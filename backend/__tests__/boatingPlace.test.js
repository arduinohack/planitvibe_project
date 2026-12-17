jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const { Event } = require('../models/Event');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');

jest.setTimeout(30000);

let mongo;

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
  return loginRes.body.token;
}

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'trip',
      name: 'Harbor',
      destination: 'Nassau',
      startDate: '2026-08-01T00:00:00.000Z',
      endDate: '2026-08-10T00:00:00.000Z',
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
  await Promise.all([
    User.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    Event.deleteMany({}),
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('boating create times and endpoint place ids', () => {
  test('create stores equal clocks and duration 0', async () => {
    const token = await registerAndLogin('boating-create@example.com');
    const planId = await createPlan(token);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Harbor run',
        type: 'boating',
        planId,
        startTime: '2026-07-01T10:00:00.000Z',
        endTime: '2026-07-01T12:30:00.000Z',
        durationMinutes: 150,
        origin: 'Miami',
        destination: 'Nassau',
        originGooglePlaceId: '  place-miami  ',
        destinationGooglePlaceId: 'place-nassau',
      });

    expect(created.status).toBe(201);
    expect(new Date(created.body.startTime).toISOString()).toBe('2026-07-01T10:00:00.000Z');
    expect(new Date(created.body.endTime).toISOString()).toBe('2026-07-01T10:00:00.000Z');
    expect(created.body.durationMinutes).toBe(0);
    expect(created.body.duration).toBe(0);
    expect(created.body.originGooglePlaceId).toBe('place-miami');
    expect(created.body.destinationGooglePlaceId).toBe('place-nassau');
    expect(created.body.serviceProvider == null || created.body.serviceProvider === '').toBe(true);

    const updated = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Harbor run',
        type: 'boating',
        startTime: '2026-07-01T10:00:00.000Z',
        endTime: '2026-07-01T11:30:00.000Z',
        durationMinutes: 90,
        origin: 'Miami harbor',
        destination: 'Nassau',
        originGooglePlaceId: '',
        destinationGooglePlaceId: 'place-nassau',
      });

    expect(updated.status).toBe(200);
    expect(new Date(updated.body.endTime).toISOString()).toBe('2026-07-01T11:30:00.000Z');
    expect(updated.body.durationMinutes).toBe(90);
    expect(updated.body.originGooglePlaceId).toBe('');
    expect(updated.body.destinationGooglePlaceId).toBe('place-nassau');

    const riding = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({ type: 'train_ferry' });
    expect(riding.status).toBe(200);
    expect(riding.body.originGooglePlaceId).toBe('');
    expect(riding.body.destinationGooglePlaceId).toBe('place-nassau');
    expect(riding.body.origin).toBe('Miami harbor');

    const driving = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({ type: 'drive' });
    expect(driving.status).toBe(200);
    expect(driving.body.originGooglePlaceId || '').toBe('');
    expect(driving.body.destinationGooglePlaceId || '').toBe('');
    expect(driving.body.origin || '').toBe('');
  });

  test('a non-boating create keeps the sent duration', async () => {
    const token = await registerAndLogin('boating-tour@example.com');
    const planId = await createPlan(token);
    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Walk',
        type: 'tour',
        planId,
        startTime: '2026-07-01T10:00:00.000Z',
        durationMinutes: 90,
      });
    expect(created.status).toBe(201);
    expect(created.body.durationMinutes).toBe(90);
    expect(new Date(created.body.endTime).toISOString()).toBe('2026-07-01T11:30:00.000Z');
  });
});
