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
const Invitation = require('../models/Invitation');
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
  return { token: loginRes.body.token, userId: loginRes.body.user && loginRes.body.user._id };
}

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'trip',
      name: 'Northeast',
      destination: 'Washington',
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
    Invitation.deleteMany({}),
    Event.deleteMany({}),
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('train origin and destination places', () => {
  test('Train saves place names and Place IDs, and text-only ends stay allowed', async () => {
    const { token } = await registerAndLogin('train-place-owner@example.com');
    const planId = await createPlan(token);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Northeast Regional',
        type: 'train',
        planId,
        origin: 'Penn Station',
        destination: 'Union Station',
        originGooglePlaceId: '  place-penn  ',
        destinationGooglePlaceId: 'place-union',
        originTimeZone: 'America/New_York',
        destinationTimeZone: 'America/New_York',
        startTime: '2026-08-02T14:00:00.000Z',
        endTime: '2026-08-02T17:30:00.000Z',
      });

    expect(created.status).toBe(201);
    expect(created.body.type).toBe('train');
    expect(created.body.origin).toBe('Penn Station');
    expect(created.body.destination).toBe('Union Station');
    expect(created.body.originGooglePlaceId).toBe('place-penn');
    expect(created.body.destinationGooglePlaceId).toBe('place-union');
    expect(created.body.originTimeZone).toBe('America/New_York');
    expect(created.body.destinationTimeZone).toBe('America/New_York');
    expect(created.body.legs || []).toEqual([]);

    const textOnly = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({
        origin: 'Moynihan Train Hall',
        destination: 'Union Station',
        originGooglePlaceId: '',
        destinationGooglePlaceId: '',
      });
    expect(textOnly.status).toBe(200);
    expect(textOnly.body.type).toBe('train');
    expect(textOnly.body.origin).toBe('Moynihan Train Hall');
    expect(textOnly.body.destination).toBe('Union Station');
    expect(textOnly.body.originGooglePlaceId || '').toBe('');
    expect(textOnly.body.destinationGooglePlaceId || '').toBe('');
    expect(textOnly.body.legs || []).toEqual([]);
  });

  test('a guest can read Train place names and cannot change them', async () => {
    const owner = await registerAndLogin('train-place-guest-owner@example.com');
    const guest = await registerAndLogin('train-place-guest@example.com');
    const planId = await createPlan(owner.token);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${owner.token}`)
      .send({
        name: 'Northeast Regional',
        type: 'train',
        planId,
        origin: 'Penn Station',
        destination: 'Union Station',
        originGooglePlaceId: 'place-penn',
        destinationGooglePlaceId: 'place-union',
        originTimeZone: 'America/New_York',
        destinationTimeZone: 'America/New_York',
        startTime: '2026-08-02T14:00:00.000Z',
        endTime: '2026-08-02T17:30:00.000Z',
      });
    expect(created.status).toBe(201);

    const inviteRes = await request(app)
      .post(`/api/plans/${planId}/invite`)
      .set('Authorization', `Bearer ${owner.token}`)
      .send({ email: 'train-place-guest@example.com', role: 'Guest' });
    expect(inviteRes.status).toBe(201);
    const acceptRes = await request(app)
      .post(`/api/invites/invitations/${inviteRes.body.invitation._id}/respond`)
      .set('Authorization', `Bearer ${guest.token}`)
      .send({ status: 'accepted' });
    expect(acceptRes.status).toBe(200);

    const itinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${guest.token}`);
    expect(itinerary.status).toBe(200);
    const row = (itinerary.body.events || []).find((event) => event._id === created.body._id);
    expect(row).toBeTruthy();
    expect(row.type).toBe('train');
    expect(row.origin).toBe('Penn Station');
    expect(row.destination).toBe('Union Station');
    expect(row.originGooglePlaceId).toBe('place-penn');
    expect(row.destinationGooglePlaceId).toBe('place-union');

    const denied = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${guest.token}`)
      .send({ origin: 'Changed', originGooglePlaceId: '' });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only Owner or Collaborator can change activities');

    const stored = await Event.findById(created.body._id).lean();
    expect(stored.type).toBe('train');
    expect(stored.origin).toBe('Penn Station');
    expect(stored.destination).toBe('Union Station');
    expect(stored.originGooglePlaceId).toBe('place-penn');
    expect(stored.destinationGooglePlaceId).toBe('place-union');
  });
});
