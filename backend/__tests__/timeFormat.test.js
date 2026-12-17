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

async function setUserTimeFormat(token, userId, timeFormat) {
  return request(app)
    .patch(`/api/auth/users/${userId}`)
    .set('Authorization', `Bearer ${token}`)
    .send({ timeFormat });
}

async function createPlan(token, name) {
  return request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'trip',
      name,
      destination: 'Paris',
      timeZone: 'UTC',
    });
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
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('plan and user time format', () => {
  test('create copies the user default and a later user change leaves existing plans', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-time@example.com',
    });

    const twelve = await createPlan(ada.token, 'Morning');
    expect(twelve.status).toBe(201);
    expect(twelve.body.plan.timeFormat).toBe('12');

    const savedUser = await setUserTimeFormat(ada.token, ada.userId, '24');
    expect(savedUser.status).toBe(200);
    expect(savedUser.body.user.timeFormat).toBe('24');

    const storedTwelve = await Plan.findById(twelve.body.plan._id);
    expect(storedTwelve.timeFormat).toBe('12');

    const twentyFour = await createPlan(ada.token, 'Afternoon');
    expect(twentyFour.status).toBe(201);
    expect(twentyFour.body.plan.timeFormat).toBe('24');

    const listed = await request(app)
      .get('/api/plans')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(listed.status).toBe(200);
    const byName = Object.fromEntries(
      listed.body.plans.map((plan) => [plan.name, plan.timeFormat]),
    );
    expect(byName.Morning).toBe('12');
    expect(byName.Afternoon).toBe('24');

    const one = await request(app)
      .get(`/api/plans/${twelve.body.plan._id}`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(one.status).toBe(200);
    expect(one.body.plan.timeFormat).toBe('12');

    const me = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(me.status).toBe(200);
    expect(me.body.timeFormat).toBe('24');
  });

  test('an owner or collaborator can change the plan time format', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-edit-time@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-edit-time@example.com',
    });
    const created = await createPlan(ada.token, 'Paris');
    expect(created.status).toBe(201);
    const planId = created.body.plan._id;
    await acceptRole(
      ada.token,
      grace.token,
      planId,
      'grace-edit-time@example.com',
      'Collaborator',
    );

    const ownerEdit = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ timeFormat: '24' });
    expect(ownerEdit.status).toBe(200);
    expect(ownerEdit.body.plan.timeFormat).toBe('24');

    const collaboratorEdit = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({ timeFormat: '12' });
    expect(collaboratorEdit.status).toBe(200);
    expect(collaboratorEdit.body.plan.timeFormat).toBe('12');

    const stored = await Plan.findById(planId);
    expect(stored.timeFormat).toBe('12');
  });

  test('a guest cannot change the plan time format', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-guest-time@example.com',
    });
    const alan = await registerAndLogin({
      firstName: 'Alan',
      lastName: 'Turing',
      email: 'alan-guest-time@example.com',
    });
    await setUserTimeFormat(ada.token, ada.userId, '24');
    const created = await createPlan(ada.token, 'Paris');
    expect(created.body.plan.timeFormat).toBe('24');
    const planId = created.body.plan._id;
    await acceptRole(
      ada.token,
      alan.token,
      planId,
      'alan-guest-time@example.com',
      'Guest',
    );

    const denied = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send({ timeFormat: '12' });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only Owner or Collaborator can edit a plan');

    const stored = await Plan.findById(planId);
    expect(stored.timeFormat).toBe('24');
  });

  test('an invalid time format is rejected', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-bad-time@example.com',
    });
    const created = await createPlan(ada.token, 'Paris');
    const planId = created.body.plan._id;

    const rejected = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ timeFormat: 'am' });
    expect(rejected.status).toBe(400);
    expect(rejected.body.message).toBe('Time format must be 12 or 24');

    const stored = await Plan.findById(planId);
    expect(stored.timeFormat).toBe('12');

    const userRejected = await setUserTimeFormat(ada.token, ada.userId, 'pm');
    expect(userRejected.status).toBe(400);
    const user = await User.findById(ada.userId);
    expect(user.timeFormat).toBe('12');
  });
});
