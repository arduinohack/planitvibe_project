jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const { DateTime } = require('luxon');
const app = require('../app');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const Invitation = require('../models/Invitation');
const { Event } = require('../models/Event');

jest.setTimeout(30000);

let mongo;

const columnMap = JSON.stringify({
  name: 'name',
  type: 'type',
  startTime: 'startTime',
  endTime: 'endTime',
  location: 'location',
});

const parisCsv = [
  'name,type,startTime,endTime,location',
  'Museum,tour,2026-06-01 15:00,2026-06-01 18:00,"Louvre, Paris"',
  'Flight,flight,2026-06-01T08:00:00Z,2026-06-01T12:00:00+02:00,CDG',
  ',tour,2026-06-01 09:00,2026-06-01 10:00,Skip me',
  'Walk,,2026-06-01 09:00,,River',
  '',
].join('\n');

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

function postImport(token, csv, filename = 'import.csv', fields = {}) {
  const req = request(app).post('/api/plans/import');
  if (token) req.set('Authorization', `Bearer ${token}`);
  const body = {
    type: 'trip',
    destination: 'Paris',
    timeZone: 'Europe/Paris',
    ...fields,
  };
  req.field('map', columnMap)
    .field('type', body.type)
    .field('destination', body.destination)
    .field('timeZone', body.timeZone);
  if (body.name) req.field('name', body.name);
  return req.attach('file', Buffer.from(csv, 'utf8'), filename);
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

describe('csv plan import', () => {
  test('owner import creates a new plan with only that owner', async () => {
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

    const planRes = await request(app)
      .post('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'trip',
        name: 'Paris',
        destination: 'Paris',
        location: 'Hotel',
        startDate: '2026-06-01',
        endDate: '2026-06-08',
        timeZone: 'Europe/Paris',
        budget: 50,
      });
    expect(planRes.status).toBe(201);
    const planId = planRes.body.plan._id;

    await acceptRole(ada.token, grace.token, planId, 'grace@example.com', 'Collaborator');
    await acceptRole(ada.token, alan.token, planId, 'alan@example.com', 'Guest');

    const dinner = await request(app)
      .post('/api/activities')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        name: 'Dinner',
        type: 'dining',
        planId,
        startTime: '2026-06-01T19:00:00.000Z',
        endTime: '2026-06-01T21:00:00.000Z',
      });
    expect(dinner.status).toBe(201);

    const stamp = DateTime.now().setZone('Europe/Paris').toFormat('yyyy-MM-dd');
    const imported = await postImport(ada.token, parisCsv);
    expect(imported.status).toBe(201);
    expect(imported.body.planId).toBeTruthy();
    expect(imported.body.planId).not.toBe(planId);
    expect(imported.body.name).toBe(`Paris ${stamp} 1`);
    expect(imported.body.inserted).toBe(3);
    expect(imported.body.skipped).toBe(1);

    const created = await Plan.findById(imported.body.planId);
    const source = await Plan.findById(planId);
    expect(created.type).toBe('trip');
    expect(created.destination).toBe('Paris');
    expect(created.location || '').toBe('');
    expect(created.timeZone).toBe('Europe/Paris');
    expect(created.budget).toBe(0);
    expect(created.startDate == null).toBe(true);
    expect(created.endDate == null).toBe(true);
    expect(created.sourcePlanId || '').toBe('');
    expect(created.ownerId).toBe(ada.userId);
    expect(created.participants || []).toHaveLength(0);

    const members = await PlanUser.find({ planId: imported.body.planId });
    expect(members).toHaveLength(1);
    expect(members[0].userId).toBe(ada.userId);
    expect(members[0].role).toBe('Owner');
    expect(await PlanUser.findOne({ planId: imported.body.planId, userId: grace.userId })).toBeNull();
    expect(await PlanUser.findOne({ planId: imported.body.planId, userId: alan.userId })).toBeNull();

    const sourceMembers = await PlanUser.find({ planId });
    expect(sourceMembers.map((row) => row.userId).sort()).toEqual(
      [ada.userId, grace.userId, alan.userId].sort(),
    );

    const activities = await Event.find({ planId: imported.body.planId });
    expect(activities).toHaveLength(3);
    expect(activities.every((row) => row.ownerId === ada.userId)).toBe(true);
    const museum = activities.find((row) => row.name === 'Museum');
    const flight = activities.find((row) => row.name === 'Flight');
    const walk = activities.find((row) => row.name === 'Walk');
    expect(museum.type).toBe('tour');
    expect(museum.location).toBe('Louvre, Paris');
    expect(museum.startTime.toISOString()).toBe('2026-06-01T13:00:00.000Z');
    expect(museum.endTime.toISOString()).toBe('2026-06-01T16:00:00.000Z');
    expect(flight.startTime.toISOString()).toBe('2026-06-01T08:00:00.000Z');
    expect(flight.endTime.toISOString()).toBe('2026-06-01T10:00:00.000Z');
    expect(walk.type).toBe('activity');
    expect(walk.location).toBe('River');
    expect(walk.startTime.toISOString()).toBe('2026-06-01T07:00:00.000Z');
    expect(walk.endTime == null).toBe(true);
    expect(activities.some((row) => row.name === 'Dinner')).toBe(false);

    const sourceEvents = await Event.find({ planId });
    expect(sourceEvents.map((row) => row.name)).toEqual(['Dinner']);

    // The second import is this owner's third plan. Plus lifts the trial cap.
    await User.updateOne({ _id: ada.userId }, { $set: { plusActive: true } });
    const again = await postImport(
      ada.token,
      'name,type,startTime,endTime,location\nCafe,dining,2026-06-02 12:00,,Left Bank\n',
    );
    expect(again.status).toBe(201);
    expect(again.body.name).toBe(`Paris ${stamp} 2`);
    expect(again.body.inserted).toBe(1);
    expect(again.body.skipped).toBe(0);

    await User.updateOne(
      { _id: grace.userId },
      { $set: { tier: 'plus', plusActive: true, subscriptionStatus: 'active' } },
    );
    const graceImport = await postImport(
      grace.token,
      'name,type,startTime,endTime,location\nMarket,tour,2026-06-03 10:00,,Rue Cler\n',
    );
    expect(graceImport.status).toBe(201);
    expect(graceImport.body.name).toBe(`Paris ${stamp} 3`);
    const graceMembers = await PlanUser.find({ planId: graceImport.body.planId });
    expect(graceMembers).toHaveLength(1);
    expect(graceMembers[0].userId).toBe(grace.userId);
    expect(graceMembers[0].role).toBe('Owner');
    expect(await PlanUser.findOne({ planId: graceImport.body.planId, userId: ada.userId })).toBeNull();
    expect(await PlanUser.findOne({ planId: graceImport.body.planId, userId: alan.userId })).toBeNull();
  });

  test('a past trial with no subscription cannot import', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planRes = await request(app)
      .post('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'trip',
        name: 'Paris',
        destination: 'Paris',
        timeZone: 'UTC',
      });
    expect(planRes.status).toBe(201);
    const planId = planRes.body.plan._id;
    await User.updateOne(
      { _id: ada.userId },
      {
        $set: {
          tier: 'trial',
          plusActive: false,
          subscriptionStatus: '',
          trialStartedAt: new Date('2020-01-01T00:00:00.000Z'),
          trialEndsAt: new Date('2020-01-15T00:00:00.000Z'),
        },
      },
    );

    const beforePlans = await Plan.countDocuments();
    const beforeEvents = await Event.countDocuments();
    const beforeMembers = await PlanUser.countDocuments();
    const denied = await postImport(ada.token, parisCsv, 'import.csv', { timeZone: 'UTC' });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Subscription or free trial required to create a plan');
    expect(await Plan.countDocuments()).toBe(beforePlans);
    expect(await Event.countDocuments()).toBe(beforeEvents);
    expect(await PlanUser.countDocuments()).toBe(beforeMembers);
  });

  test('a user who never started a trial cannot import', async () => {
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace@example.com',
    });

    const beforePlans = await Plan.countDocuments();
    const beforeEvents = await Event.countDocuments();
    const denied = await postImport(grace.token, parisCsv);
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Subscription or free trial required to create a plan');
    expect(await Plan.countDocuments()).toBe(beforePlans);
    expect(await Event.countDocuments()).toBe(beforeEvents);
    expect(await PlanUser.countDocuments({ userId: grace.userId, role: 'Owner' })).toBe(0);
  });

  test('import without a token is 401', async () => {
    const res = await request(app).post('/api/plans/import');
    expect(res.status).toBe(401);
    expect(res.body.message).toBe('No token, authorization denied');
    expect(await Plan.countDocuments()).toBe(0);
  });

  test('a custom plan name and a default type are used when type is unmapped', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planRes = await request(app)
      .post('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'trip',
        name: 'Paris',
        destination: 'Paris',
        timeZone: 'Europe/Paris',
      });
    expect(planRes.status).toBe(201);
    const planId = planRes.body.plan._id;
    const csv = [
      'title,begin,finish,place',
      'Museum,2026-06-01 15:00,2026-06-01 18:00,Louvre',
      ',2026-06-01 09:00,2026-06-01 10:00,Skip',
    ].join('\n');
    const map = JSON.stringify({
      name: 'title',
      startTime: 'begin',
      endTime: 'finish',
      location: 'place',
    });

    const imported = await request(app)
      .post('/api/plans/import')
      .set('Authorization', `Bearer ${ada.token}`)
      .field('map', map)
      .field('type', 'trip')
      .field('destination', 'Lyon')
      .field('timeZone', 'Europe/Paris')
      .field('name', 'Spring trip')
      .field('defaultType', 'dining')
      .attach('file', Buffer.from(csv, 'utf8'), 'import.csv');

    expect(imported.status).toBe(201);
    expect(imported.body.planId).toBeTruthy();
    expect(imported.body.planId).not.toBe(planId);
    expect(imported.body.name).toBe('Spring trip');
    expect(imported.body.inserted).toBe(1);
    expect(imported.body.skipped).toBe(1);
    const created = await Plan.findById(imported.body.planId);
    expect(created.name).toBe('Spring trip');
    expect(created.type).toBe('trip');
    expect(created.destination).toBe('Lyon');
    expect(created.location || '').toBe('');
    expect(created.timeZone).toBe('Europe/Paris');
    expect(created.startDate == null).toBe(true);
    expect(created.endDate == null).toBe(true);
    expect(created.ownerId).toBe(ada.userId);
    const members = await PlanUser.find({ planId: imported.body.planId });
    expect(members).toHaveLength(1);
    expect(members[0].userId).toBe(ada.userId);
    expect(members[0].role).toBe('Owner');
    const activities = await Event.find({ planId: imported.body.planId });
    expect(activities).toHaveLength(1);
    expect(activities[0].name).toBe('Museum');
    expect(activities[0].type).toBe('dining');
    expect(activities[0].location).toBe('Louvre');
    expect(activities[0].startTime.toISOString()).toBe('2026-06-01T13:00:00.000Z');
  });

  test('an xlsx file is rejected', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planRes = await request(app)
      .post('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'trip',
        name: 'Paris',
        destination: 'Paris',
        timeZone: 'UTC',
      });
    expect(planRes.status).toBe(201);
    const before = await Plan.countDocuments();
    const res = await postImport(ada.token, parisCsv, 'sheet.xlsx', { timeZone: 'UTC' });
    expect(res.status).toBe(400);
    expect(res.body.message).toBe('Only a CSV file can be imported');
    expect(await Plan.countDocuments()).toBe(before);
    expect(await Event.countDocuments()).toBe(0);
  });

  test('a subscribed user can import an event without an existing plan', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await User.updateOne(
      { _id: ada.userId },
      { $set: { tier: 'plus', plusActive: true, subscriptionStatus: 'active' } },
    );

    const imported = await postImport(
      ada.token,
      'name,type\nTalk,tour\n',
      'import.csv',
      {
        type: 'event',
        destination: 'Hall A',
        timeZone: 'America/New_York',
        name: 'Summit',
      },
    );
    expect(imported.status).toBe(201);
    expect(imported.body.name).toBe('Summit');
    expect(await Plan.countDocuments()).toBe(1);
    const created = await Plan.findById(imported.body.planId);
    expect(created.type).toBe('plan');
    expect(created.destination).toBe('Hall A');
    expect(created.location).toBe('Hall A');
    expect(created.timeZone).toBe('America/New_York');
    expect(created.ownerId).toBe(ada.userId);
    const members = await PlanUser.find({ planId: imported.body.planId });
    expect(members).toHaveLength(1);
    expect(members[0].role).toBe('Owner');
    const activities = await Event.find({ planId: imported.body.planId });
    expect(activities).toHaveLength(1);
    expect(activities[0].name).toBe('Talk');
    expect(activities[0].type).toBe('tour');

    const asPlan = await postImport(
      ada.token,
      'name,type\nWorkshop,tour\n',
      'import.csv',
      { type: 'plan', destination: 'Hall B', timeZone: 'UTC', name: 'Workshop' },
    );
    expect(asPlan.status).toBe(201);
    const stored = await Plan.findById(asPlan.body.planId);
    expect(stored.type).toBe('plan');
    expect(stored.location).toBe('Hall B');
    expect(stored.destination).toBe('Hall B');
  });

  test('import rejects a missing destination, a bad type, and a bad time zone', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planRes = await request(app)
      .post('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'trip',
        name: 'Paris',
        destination: 'Paris',
        timeZone: 'UTC',
      });
    expect(planRes.status).toBe(201);

    const missing = await request(app)
      .post('/api/plans/import')
      .set('Authorization', `Bearer ${ada.token}`)
      .field('map', columnMap)
      .field('type', 'trip')
      .field('timeZone', 'UTC')
      .attach('file', Buffer.from(parisCsv, 'utf8'), 'import.csv');
    expect(missing.status).toBe(400);
    expect(missing.body.message).toBe('Destination is required');

    const badType = await postImport(ada.token, parisCsv, 'import.csv', { type: 'balloon' });
    expect(badType.status).toBe(400);
    expect(badType.body.message).toBe('Type must be trip or event');

    const badZone = await postImport(ada.token, parisCsv, 'import.csv', { timeZone: 'EST' });
    expect(badZone.status).toBe(400);
    expect(badZone.body.message).toBe('Time zone must be an IANA name');
    expect(await Plan.countDocuments()).toBe(1);
    expect(await Event.countDocuments()).toBe(0);
  });

  test('a supplied name that the caller owns returns 409 and a new name still imports', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planRes = await request(app)
      .post('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'trip',
        name: 'Spring trip',
        destination: 'Paris',
        timeZone: 'Europe/Paris',
      });
    expect(planRes.status).toBe(201);
    const planId = planRes.body.plan._id;

    const beforePlans = await Plan.countDocuments();
    const beforeEvents = await Event.countDocuments();
    const conflict = await postImport(ada.token, parisCsv, 'import.csv', { name: 'Spring trip' });
    expect(conflict.status).toBe(409);
    expect(conflict.body).toEqual({
      existingPlanId: planId,
      existingPlanName: 'Spring trip',
      message: 'A plan named Spring trip already exists',
    });
    expect(await Plan.countDocuments()).toBe(beforePlans);
    expect(await Event.countDocuments()).toBe(beforeEvents);
    expect(await Plan.findById(planId)).toBeTruthy();

    const imported = await postImport(ada.token, parisCsv, 'import.csv', { name: 'Autumn trip' });
    expect(imported.status).toBe(201);
    expect(imported.body.name).toBe('Autumn trip');
    expect(imported.body.planId).not.toBe(planId);
    expect(imported.body.inserted).toBe(3);
    const created = await Plan.findById(imported.body.planId);
    expect(created.ownerId).toBe(ada.userId);
    expect(await Event.countDocuments({ planId: imported.body.planId })).toBe(3);
    expect(await Plan.findById(planId)).toBeTruthy();
  });

  test('an empty plan name does not conflict, and another member\'s plan does not either', async () => {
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
    const planRes = await request(app)
      .post('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'trip',
        name: 'Harbor',
        destination: 'Paris',
        timeZone: 'Europe/Paris',
      });
    expect(planRes.status).toBe(201);
    const planId = planRes.body.plan._id;
    await acceptRole(ada.token, grace.token, planId, 'grace@example.com', 'Collaborator');
    await acceptRole(ada.token, alan.token, planId, 'alan@example.com', 'Guest');
    await User.updateOne(
      { _id: grace.userId },
      { $set: { tier: 'plus', plusActive: true, subscriptionStatus: 'active' } },
    );
    await User.updateOne(
      { _id: alan.userId },
      { $set: { tier: 'plus', plusActive: true, subscriptionStatus: 'active' } },
    );

    const stamp = DateTime.now().setZone('Europe/Paris').toFormat('yyyy-MM-dd');
    const generated = await postImport(ada.token, parisCsv, 'import.csv', { name: '   ' });
    expect(generated.status).toBe(201);
    expect(generated.body.name).toBe(`Paris ${stamp} 1`);

    const graceImport = await postImport(grace.token, parisCsv, 'import.csv', { name: 'Harbor' });
    expect(graceImport.status).toBe(201);
    expect(graceImport.body.name).toBe('Harbor');
    expect(graceImport.body.planId).not.toBe(planId);
    const gracePlan = await Plan.findById(graceImport.body.planId);
    expect(gracePlan.ownerId).toBe(grace.userId);

    const alanImport = await postImport(alan.token, parisCsv, 'import.csv', { name: 'Harbor' });
    expect(alanImport.status).toBe(201);
    expect(alanImport.body.planId).not.toBe(planId);
    expect((await Plan.findById(alanImport.body.planId)).ownerId).toBe(alan.userId);

    const adaPlan = await Plan.findById(planId);
    expect(adaPlan.name).toBe('Harbor');
    expect(adaPlan.ownerId).toBe(ada.userId);
    expect(await Plan.countDocuments({ name: 'Harbor' })).toBe(3);
  });
});
