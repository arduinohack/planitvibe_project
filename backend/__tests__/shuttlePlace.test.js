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
      name: 'Airport run',
      destination: 'Boston',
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

describe('shuttle origin and destination places', () => {
  test('Shuttle saves place names and Place IDs, and text-only ends stay allowed', async () => {
    const { token } = await registerAndLogin('shuttle-place-owner@example.com');
    const planId = await createPlan(token);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Airport shuttle',
        type: 'shuttle',
        planId,
        origin: 'Hotel lobby',
        originCountry: 'US',
        destination: 'Airport',
        originGooglePlaceId: '  place-hotel  ',
        destinationGooglePlaceId: 'place-airport',
        startTime: '2026-08-02T14:00:00.000Z',
        endTime: '2026-08-02T15:00:00.000Z',
        startTimeZone: 'America/New_York',
        endTimeZone: 'America/New_York',
      });

    expect(created.status).toBe(201);
    expect(created.body.type).toBe('shuttle');
    expect(created.body.origin).toBe('Hotel lobby');
    expect(created.body.destination).toBe('Airport');
    expect(created.body.originGooglePlaceId).toBe('place-hotel');
    expect(created.body.destinationGooglePlaceId).toBe('place-airport');
    expect(created.body.originCountry).toBe('US');

    const textOnly = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({
        origin: 'Front desk',
        destination: 'Airport',
        originGooglePlaceId: '',
        destinationGooglePlaceId: '',
      });
    expect(textOnly.status).toBe(200);
    expect(textOnly.body.type).toBe('shuttle');
    expect(textOnly.body.origin).toBe('Front desk');
    expect(textOnly.body.destination).toBe('Airport');
    expect(textOnly.body.originGooglePlaceId || '').toBe('');
    expect(textOnly.body.destinationGooglePlaceId || '').toBe('');
  });

  test('a guest can read Shuttle place names and cannot change them', async () => {
    const owner = await registerAndLogin('shuttle-place-guest-owner@example.com');
    const guest = await registerAndLogin('shuttle-place-guest@example.com');
    const planId = await createPlan(owner.token);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${owner.token}`)
      .send({
        name: 'Airport shuttle',
        type: 'shuttle',
        planId,
        origin: 'Hotel lobby',
        destination: 'Airport',
        originGooglePlaceId: 'place-hotel',
        destinationGooglePlaceId: 'place-airport',
        startTime: '2026-08-02T14:00:00.000Z',
        endTime: '2026-08-02T15:00:00.000Z',
      });
    expect(created.status).toBe(201);

    const inviteRes = await request(app)
      .post(`/api/plans/${planId}/invite`)
      .set('Authorization', `Bearer ${owner.token}`)
      .send({ email: 'shuttle-place-guest@example.com', role: 'Guest' });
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
    expect(row.type).toBe('shuttle');
    expect(row.origin).toBe('Hotel lobby');
    expect(row.destination).toBe('Airport');
    expect(row.originGooglePlaceId).toBe('place-hotel');
    expect(row.destinationGooglePlaceId).toBe('place-airport');

    const denied = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${guest.token}`)
      .send({ origin: 'Changed', originGooglePlaceId: '' });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only Owner or Collaborator can change activities');

    const stored = await Event.findById(created.body._id).lean();
    expect(stored.type).toBe('shuttle');
    expect(stored.origin).toBe('Hotel lobby');
    expect(stored.destination).toBe('Airport');
    expect(stored.originGooglePlaceId).toBe('place-hotel');
    expect(stored.destinationGooglePlaceId).toBe('place-airport');
  });
});
