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

describe('owner plan update', () => {
  test('the owner can edit plan details without changing type or owner', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);

    const updated = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Lyon',
        destination: 'Lyon',
        startDate: '2026-07-01T00:00:00.000Z',
        endDate: '2026-07-08T00:00:00.000Z',
        timeZone: 'Europe/Paris',
        budget: 2400,
        ownerId: 'someone-else',
      });
    expect(updated.status).toBe(200);
    expect(updated.body.plan.name).toBe('Lyon');
    expect(updated.body.plan.destination).toBe('Lyon');
    expect(updated.body.plan.timeZone).toBe('Europe/Paris');
    expect(updated.body.plan.budget).toBe(2400);
    expect(updated.body.plan.type).toBe('trip');
    expect(updated.body.plan.ownerId).toBe(ada.userId);

    const stored = await Plan.findById(planId);
    expect(stored.name).toBe('Lyon');
    expect(stored.destination).toBe('Lyon');
    expect(stored.timeZone).toBe('Europe/Paris');
    expect(stored.budget).toBe(2400);
    expect(stored.startDate.toISOString()).toBe('2026-07-01T00:00:00.000Z');
    expect(stored.endDate.toISOString()).toBe('2026-07-08T00:00:00.000Z');
    expect(stored.type).toBe('trip');
    expect(stored.ownerId).toBe(ada.userId);
  });

  test('a collaborator can edit name, destination, budget, and time zone', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, grace.token, planId, 'grace@example.com', 'Collaborator');

    const updated = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({
        name: 'Rome',
        destination: 'Rome',
        budget: 80.5,
        timeZone: 'Europe/Rome',
        ownerId: grace.userId,
      });
    expect(updated.status).toBe(200);
    expect(updated.body.plan.name).toBe('Rome');
    expect(updated.body.plan.destination).toBe('Rome');
    expect(updated.body.plan.budget).toBe(80.5);
    expect(updated.body.plan.timeZone).toBe('Europe/Rome');
    expect(updated.body.plan.ownerId).toBe(ada.userId);
    expect(updated.body.plan.type).toBe('trip');

    const stored = await Plan.findById(planId);
    expect(stored.name).toBe('Rome');
    expect(stored.destination).toBe('Rome');
    expect(stored.budget).toBe(80.5);
    expect(stored.timeZone).toBe('Europe/Rome');
    expect(stored.ownerId).toBe(ada.userId);
  });

  test('a guest cannot edit the plan', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const alan = await registerAndLogin({
      firstName: 'Alan',
      lastName: 'Turing',
      email: 'alan@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, alan.token, planId, 'alan@example.com', 'Guest');

    const denied = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send({ name: 'Taken' });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only Owner or Collaborator can edit a plan');
    expect((await Plan.findById(planId)).name).toBe('Paris');
  });

  test('an empty name is 400 and a bad budget or time zone is 400', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);

    const blank = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ name: '   ' });
    expect(blank.status).toBe(400);
    expect(blank.body.message).toBe('Name is required');

    const budget = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: '12' });
    expect(budget.status).toBe(400);
    expect(budget.body.message).toBe('Budget must be a number');

    const zone = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ timeZone: 'Not a zone' });
    expect(zone.status).toBe(400);
    expect(zone.body.message).toBe('Time zone must be an IANA name');

    const stored = await Plan.findById(planId);
    expect(stored.name).toBe('Paris');
    expect(stored.budget).toBe(0);
    expect(stored.timeZone).toBe('UTC');
  });

  test('a plan time zone stores an IANA name and rejects an abbreviation', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);

    const eastern = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ timeZone: 'America/New_York' });
    expect(eastern.status).toBe(200);
    expect(eastern.body.plan.timeZone).toBe('America/New_York');
    expect((await Plan.findById(planId)).timeZone).toBe('America/New_York');

    for (const zone of ['EST', 'EDT', 'Eastern DT', '-05:00']) {
      const rejected = await request(app)
        .put(`/api/plans/${planId}`)
        .set('Authorization', `Bearer ${ada.token}`)
        .send({ timeZone: zone });
      expect(rejected.status).toBe(400);
      expect(rejected.body.message).toBe('Time zone must be an IANA name');
    }
    expect((await Plan.findById(planId)).timeZone).toBe('America/New_York');
  });

  test('a number budget is saved and a blank budget clears it', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);

    const saved = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: 42 });
    expect(saved.status).toBe(200);
    expect(saved.body.plan.budget).toBe(42);

    const listed = await request(app)
      .get('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(listed.status).toBe(200);
    expect(listed.body.plans.find((plan) => plan._id === planId).budget).toBe(42);

    const cleared = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: '' });
    expect(cleared.status).toBe(200);
    expect(cleared.body.plan.budget).toBeNull();
    expect((await Plan.findById(planId).lean()).budget).toBeNull();

    const listedCleared = await request(app)
      .get('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(listedCleared.body.plans.find((plan) => plan._id === planId).budget).toBeNull();

    await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: 15 });
    const spaces = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: '   ' });
    expect(spaces.status).toBe(200);
    expect(spaces.body.plan.budget).toBeNull();

    await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: 9 });
    const absent = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: null });
    expect(absent.status).toBe(200);
    expect(absent.body.plan.budget).toBeNull();

    await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: 11 });
    const omitted = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ name: 'Paris' });
    expect(omitted.status).toBe(200);
    expect(omitted.body.plan.budget).toBe(11);

    const bad = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: 'nope' });
    expect(bad.status).toBe(400);
    expect(bad.body.message).toBe('Budget must be a number');
    expect((await Plan.findById(planId).lean()).budget).toBe(11);

    const zero = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ budget: 0 });
    expect(zero.status).toBe(200);
    expect(zero.body.plan.budget).toBe(0);
    expect((await Plan.findById(planId).lean()).budget).toBe(0);
  });

  test('an owner or collaborator can hide fields and a guest cannot', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace@example.com',
    });
    const alan = await registerAndLogin({
      firstName: 'Alan',
      lastName: 'Turing',
      email: 'alan@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, grace.token, planId, 'grace@example.com', 'Collaborator');
    await acceptRole(ada.token, alan.token, planId, 'alan@example.com', 'Guest');
    const activity = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Dinner',
        type: 'dining',
        planId,
        details: 'Window seat',
        bookingReference: 'ABC123',
        cost: 40,
        startTime: '2026-07-01T18:00:00.000Z',
        endTime: '2026-07-01T19:00:00.000Z',
      });
    expect(activity.status).toBe(201);

    const hidden = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        hiddenFields: ['details', 'budget', 'destination', 'cost', 'bookingReference'],
      });
    expect(hidden.status).toBe(200);
    expect(hidden.body.plan.hiddenFields).toEqual([
      'details',
      'budget',
      'destination',
      'cost',
      'bookingReference',
    ]);
    expect(hidden.body.plan.destination).toBe('Paris');
    expect(hidden.body.plan.budget).toBe(0);
    const storedActivity = await Event.findById(activity.body._id).lean();
    expect(storedActivity.details).toBe('Window seat');
    expect(storedActivity.bookingReference).toBe('ABC123');
    expect(storedActivity.cost).toBe(40);

    const replaced = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({ hiddenFields: ['cost'] });
    expect(replaced.status).toBe(200);
    expect(replaced.body.plan.hiddenFields).toEqual(['cost']);
    expect(replaced.body.plan.destination).toBe('Paris');

    const denied = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send({ hiddenFields: ['details'] });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only Owner or Collaborator can edit a plan');
    expect((await Plan.findById(planId).lean()).hiddenFields).toEqual(['cost']);

    const bad = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ hiddenFields: ['name'] });
    expect(bad.status).toBe(400);
    expect(bad.body.message).toBe('Hidden fields are not valid');
    expect((await Plan.findById(planId).lean()).hiddenFields).toEqual(['cost']);

    const cleared = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ hiddenFields: [] });
    expect(cleared.status).toBe(200);
    expect(cleared.body.plan.hiddenFields).toEqual([]);

    const kept = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ hiddenFields: ['details'] });
    expect(kept.status).toBe(200);
    const omitted = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ name: 'Paris' });
    expect(omitted.status).toBe(200);
    expect(omitted.body.plan.hiddenFields).toEqual(['details']);
    expect((await Event.findById(activity.body._id).lean()).details).toBe('Window seat');
  });

  test('an unknown plan is 404', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const missing = await request(app)
      .put('/api/plans/missing-plan')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ name: 'Lyon' });
    expect(missing.status).toBe(404);
    expect(missing.body.message).toBe('Plan not found');
  });

  test('an owner can switch a trip to an event and back', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);

    const toEvent = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: ' Plan ',
        destination: 'Hall',
        location: 'Hall',
        roomLabel: 'Hall',
        ownerId: 'someone-else',
      });
    expect(toEvent.status).toBe(200);
    expect(toEvent.body.plan.type).toBe('plan');
    expect(toEvent.body.plan.destination).toBe('Hall');
    expect(toEvent.body.plan.location).toBe('Hall');
    expect(toEvent.body.plan.roomLabel).toBe('Hall');
    expect(toEvent.body.plan.ownerId).toBe(ada.userId);

    const eventItinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(eventItinerary.status).toBe(200);
    expect(eventItinerary.body.roomLabel).toBe('Hall');

    const back = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'trip',
        destination: 'Paris',
        location: 'Paris',
        roomLabel: 'Stage',
      });
    expect(back.status).toBe(200);
    expect(back.body.plan.type).toBe('trip');
    expect(back.body.plan.destination).toBe('Paris');
    expect(back.body.plan.location).toBe('Paris');
    expect((await Plan.findById(planId)).roomLabel).toBe('Hall');

    const tripItinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(tripItinerary.status).toBe(200);
    expect(tripItinerary.body.roomLabel).toBeUndefined();
  });

  test('a collaborator can switch the plan type and a guest cannot', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace@example.com',
    });
    const alan = await registerAndLogin({
      firstName: 'Alan',
      lastName: 'Turing',
      email: 'alan@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, grace.token, planId, 'grace@example.com', 'Collaborator');
    await acceptRole(ada.token, alan.token, planId, 'alan@example.com', 'Guest');

    const denied = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send({ type: 'plan', location: 'Hall', destination: 'Hall' });
    expect(denied.status).toBe(403);
    expect((await Plan.findById(planId)).type).toBe('trip');

    const updated = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({
        type: 'plan',
        location: 'Hall',
        destination: 'Hall',
        ownerId: grace.userId,
      });
    expect(updated.status).toBe(200);
    expect(updated.body.plan.type).toBe('plan');
    expect(updated.body.plan.location).toBe('Hall');
    expect(updated.body.plan.ownerId).toBe(ada.userId);
  });

  test('a plan type must be trip or plan and each type needs its place', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);

    const word = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ type: 'event', location: 'Hall' });
    expect(word.status).toBe(400);
    expect(word.body.message).toBe('Type must be trip or plan');

    const number = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ type: 1 });
    expect(number.status).toBe(400);
    expect(number.body.message).toBe('Type must be trip or plan');

    const missingLocation = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ type: 'plan', destination: 'Hall' });
    expect(missingLocation.status).toBe(400);
    expect(missingLocation.body.message).toBe('Location is required');

    const badLocation = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ type: 'plan', location: 4 });
    expect(badLocation.status).toBe(400);
    expect(badLocation.body.message).toBe('Location must be text');

    const blankDestination = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ destination: '   ' });
    expect(blankDestination.status).toBe(400);
    expect(blankDestination.body.message).toBe('Destination is required');
    expect((await Plan.findById(planId)).type).toBe('trip');
  });

  test('edit without a token is 401', async () => {
    const missing = await request(app)
      .put('/api/plans/missing-plan')
      .send({ name: 'Lyon' });
    expect(missing.status).toBe(401);
    expect(missing.body.message).toBe('No token, authorization denied');
  });

  test('details lists stay off until an Owner or Collaborator turns them on', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-lists@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-lists@example.com',
    });
    const alan = await registerAndLogin({
      firstName: 'Alan',
      lastName: 'Turing',
      email: 'alan-lists@example.com',
    });
    const planId = await createPlan(ada.token);
    expect((await Plan.findById(planId)).detailsRichText).toBe(false);

    await acceptRole(ada.token, grace.token, planId, 'grace-lists@example.com', 'Collaborator');
    await acceptRole(ada.token, alan.token, planId, 'alan-lists@example.com', 'Guest');

    const denied = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send({ detailsRichText: true });
    expect(denied.status).toBe(403);
    expect((await Plan.findById(planId)).detailsRichText).toBe(false);

    const invalid = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ detailsRichText: 'yes' });
    expect(invalid.status).toBe(400);
    expect(invalid.body.message).toBe('Details rich text must be true or false');

    const enabled = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ detailsRichText: true });
    expect(enabled.status).toBe(200);
    expect(enabled.body.plan.detailsRichText).toBe(true);

    const omitted = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({ name: 'Paris lists' });
    expect(omitted.status).toBe(200);
    expect(omitted.body.plan.detailsRichText).toBe(true);
    expect(omitted.body.plan.name).toBe('Paris lists');

    const disabled = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({ detailsRichText: false });
    expect(disabled.status).toBe(200);
    expect((await Plan.findById(planId)).detailsRichText).toBe(false);
  });
});
