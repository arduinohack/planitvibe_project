jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const Invitation = require('../models/Invitation');
const { Event } = require('../models/Event');

jest.setTimeout(30000);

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

async function createTrip(token) {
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

async function createEventPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'plan',
      name: 'Summit',
      location: 'Hall',
      timeZone: 'UTC',
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

async function acceptRole(ownerToken, memberToken, planId, email, role) {
  const inviteRes = await request(app)
    .post(`/api/plans/${planId}/invite`)
    .set('Authorization', `Bearer ${ownerToken}`)
    .send({ email, role });
  expect(inviteRes.status).toBe(201);
  const acceptRes = await request(app)
    .post(`/api/invites/invitations/${inviteRes.body.invitation._id}/respond`)
    .set('Authorization', `Bearer ${memberToken}`)
    .send({ status: 'accepted' });
  expect(acceptRes.status).toBe(200);
}

function activityBody(planId, extra) {
  return {
    name: 'Talk',
    type: 'tour',
    planId,
    startTime: '2026-10-20T14:00:00.000Z',
    endTime: '2026-10-20T15:00:00.000Z',
    ...extra,
  };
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

describe('event room label and activity room name', () => {
  test('owner and collaborator set the room label on an event plan', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-rooms@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-rooms@example.com',
    });
    const planId = await createEventPlan(ada.token);
    expect((await Plan.findById(planId)).roomLabel).toBe('Room');

    const labeled = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ roomLabel: '  Hall  ' });
    expect(labeled.status).toBe(200);
    expect(labeled.body.plan.roomLabel).toBe('Hall');

    await acceptRole(ada.token, grace.token, planId, 'grace-rooms@example.com', 'Collaborator');
    const byPlanner = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({ roomLabel: 'Bridge' });
    expect(byPlanner.status).toBe(200);
    expect(byPlanner.body.plan.roomLabel).toBe('Bridge');

    const cleared = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ roomLabel: '   ' });
    expect(cleared.status).toBe(200);
    expect(cleared.body.plan.roomLabel).toBe('Room');
    expect((await Plan.findById(planId)).roomLabel).toBe('Room');
  });

  test('a non-string room label is rejected and a trip ignores the field', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-label@example.com',
    });
    const eventId = await createEventPlan(ada.token);
    const bad = await request(app)
      .put(`/api/plans/${eventId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ roomLabel: 4 });
    expect(bad.status).toBe(400);
    expect(bad.body.message).toBe('Room label must be text');
    expect((await Plan.findById(eventId)).roomLabel).toBe('Room');

    const tripId = await createTrip(ada.token);
    const ignored = await request(app)
      .put(`/api/plans/${tripId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ roomLabel: 'Deck', name: 'Paris week' });
    expect(ignored.status).toBe(200);
    expect(ignored.body.plan.name).toBe('Paris week');
    expect(ignored.body.plan.roomLabel).toBe('Room');
    expect(Object.prototype.hasOwnProperty.call(ignored.body, 'roomLabel')).toBe(false);
  });

  test('a guest cannot edit the room label or an activity room name', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-guest@example.com',
    });
    const alan = await registerAndLogin({
      firstName: 'Alan',
      lastName: 'Turing',
      email: 'alan-guest@example.com',
    });
    const planId = await createEventPlan(ada.token);
    await acceptRole(ada.token, alan.token, planId, 'alan-guest@example.com', 'Guest');

    const deniedPlan = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send({ roomLabel: 'Hall' });
    expect(deniedPlan.status).toBe(403);

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send(activityBody(planId, { roomName: 'A' }));
    expect(created.status).toBe(201);

    const deniedActivity = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send({ roomName: 'B' });
    expect(deniedActivity.status).toBe(403);
    expect((await Event.findById(created.body._id)).roomName).toBe('A');
  });

  test('owner and collaborator set a room name on an event activity', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-name@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-name@example.com',
    });
    const planId = await createEventPlan(ada.token);
    await acceptRole(ada.token, grace.token, planId, 'grace-name@example.com', 'Collaborator');

    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send(activityBody(planId, { name: 'Keynote', roomName: '  Hall A  ' }));
    expect(created.status).toBe(201);
    expect(created.body.roomName).toBe('Hall A');

    const kept = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({ name: 'Opening' });
    expect(kept.status).toBe(200);
    expect(kept.body.name).toBe('Opening');
    expect(kept.body.roomName).toBe('Hall A');

    const renamed = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ roomName: 'Hall B' });
    expect(renamed.status).toBe(200);
    expect(renamed.body.roomName).toBe('Hall B');

    const cleared = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ roomName: '  ' });
    expect(cleared.status).toBe(200);
    expect(cleared.body.roomName).toBeNull();

    const bad = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send(activityBody(planId, { name: 'Bad', roomName: 3 }));
    expect(bad.status).toBe(400);
    expect(bad.body.message).toBe('Room name must be text');
  });

  test('a trip stores no room name', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-trip@example.com',
    });
    const planId = await createTrip(ada.token);
    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send(activityBody(planId, { roomName: 'Cabin' }));
    expect(created.status).toBe(201);
    expect(created.body.roomName).toBeUndefined();

    await Event.updateOne({ _id: created.body._id }, { $set: { roomName: 'Cabin' } });
    const updated = await request(app)
      .put(`/api/activities/${created.body._id}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ name: 'Walk' });
    expect(updated.status).toBe(200);
    expect(updated.body.roomName).toBeNull();
    expect((await Event.findById(created.body._id)).roomName).toBeNull();
  });

  test('an event itinerary includes the room label and each room name', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-itin@example.com',
    });
    const alan = await registerAndLogin({
      firstName: 'Alan',
      lastName: 'Turing',
      email: 'alan-itin@example.com',
    });
    const planId = await createEventPlan(ada.token);
    await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ roomLabel: 'Hall' });
    const named = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send(activityBody(planId, { name: 'Panel', roomName: 'A' }));
    const open = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send(activityBody(planId, {
        name: 'Mixer',
        startTime: '2026-10-20T16:00:00.000Z',
        endTime: '2026-10-20T17:00:00.000Z',
      }));
    expect(named.status).toBe(201);
    expect(open.status).toBe(201);

    await acceptRole(ada.token, alan.token, planId, 'alan-itin@example.com', 'Guest');
    const itinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${alan.token}`);
    expect(itinerary.status).toBe(200);
    expect(itinerary.body.roomLabel).toBe('Hall');
    const byName = Object.fromEntries(itinerary.body.events.map((event) => [event.name, event.roomName]));
    expect(byName.Panel).toBe('A');
    expect(byName.Mixer).toBeNull();
  });

  test('a trip itinerary omits the room label and room names', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-trip-itin@example.com',
    });
    const planId = await createTrip(ada.token);
    const created = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send(activityBody(planId, { name: 'Lunch' }));
    expect(created.status).toBe(201);
    await Event.updateOne({ _id: created.body._id }, { $set: { roomName: 'Cabin' } });

    const itinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(itinerary.status).toBe(200);
    expect(Object.prototype.hasOwnProperty.call(itinerary.body, 'roomLabel')).toBe(false);
    expect(itinerary.body.events).toHaveLength(1);
    expect(Object.prototype.hasOwnProperty.call(itinerary.body.events[0], 'roomName')).toBe(false);
  });
});
