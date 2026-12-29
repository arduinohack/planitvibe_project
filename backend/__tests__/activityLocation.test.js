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

const PLACE_ID = 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8';

let mongo;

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
  return { token: loginRes.body.token, userId: loginRes.body.user && loginRes.body.user._id };
}

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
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

describe('activity location', () => {
  test('Activity saves Location and a Place ID, and a guest can read them', async () => {
    const owner = await registerAndLogin('activity-location-owner@example.com');
    const guest = await registerAndLogin('activity-location-guest@example.com');
    const planId = await createPlan(owner.token);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${owner.token}`)
      .send({
        name: 'Museum visit',
        type: 'activity',
        planId,
        location: 'Louvre',
        googlePlaceId: PLACE_ID,
        startTime: '2026-08-02T10:00:00.000Z',
        endTime: '2026-08-02T12:00:00.000Z',
      });
    expect(created.status).toBe(201);
    expect(created.body.type).toBe('activity');
    expect(created.body.location).toBe('Louvre');
    expect(created.body.googlePlaceId).toBe(PLACE_ID);

    const updated = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${owner.token}`)
      .send({ location: 'Orsay', googlePlaceId: PLACE_ID });
    expect(updated.status).toBe(200);
    expect(updated.body.type).toBe('activity');
    expect(updated.body.location).toBe('Orsay');
    expect(updated.body.googlePlaceId).toBe(PLACE_ID);

    const inviteRes = await request(app)
      .post(`/api/plans/${planId}/invite`)
      .set('Authorization', `Bearer ${owner.token}`)
      .send({ email: 'activity-location-guest@example.com', role: 'Guest' });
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
    expect(row.type).toBe('activity');
    expect(row.location).toBe('Orsay');
    expect(row.googlePlaceId).toBe(PLACE_ID);
  });

  test('changing to or from Activity keeps Location and the Place ID', async () => {
    const { token } = await registerAndLogin('activity-location-type@example.com');
    const planId = await createPlan(token);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${token}`)
      .send({
        name: 'Lunch',
        type: 'dining',
        planId,
        location: 'Cafe Paris',
        googlePlaceId: PLACE_ID,
      });
    expect(created.status).toBe(201);

    const asActivity = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({ type: 'activity' });
    expect(asActivity.status).toBe(200);
    expect(asActivity.body.type).toBe('activity');
    expect(asActivity.body.location).toBe('Cafe Paris');
    expect(asActivity.body.googlePlaceId).toBe(PLACE_ID);

    const backToDining = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({ type: 'dining' });
    expect(backToDining.status).toBe(200);
    expect(backToDining.body.type).toBe('dining');
    expect(backToDining.body.location).toBe('Cafe Paris');
    expect(backToDining.body.googlePlaceId).toBe(PLACE_ID);
  });
});
