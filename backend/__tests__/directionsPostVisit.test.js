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
    user: loginRes.body.user,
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
  return res.body.plan;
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

describe('post-visit directions hours', () => {
  test('a new user defaults to 6 and a missing stored value still reads as 6', async () => {
    const ada = await registerAndLogin('ada-post@example.com');
    expect(ada.user.directionsPreVisitHours).toBe(2);
    expect(ada.user.directionsPostVisitHours).toBe(6);
    const stored = await User.findById(ada.userId).lean();
    expect(stored.directionsPostVisitHours).toBe(6);

    const profile = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(profile.status).toBe(200);
    expect(profile.body.directionsPreVisitHours).toBe(2);
    expect(profile.body.directionsPostVisitHours).toBe(6);

    const credits = await request(app)
      .get('/api/users/me/ai-credits')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(credits.status).toBe(200);
    expect(credits.body.directionsPreVisitHours).toBeUndefined();
    expect(credits.body.directionsPostVisitHours).toBeUndefined();

    await User.updateOne(
      { _id: ada.userId },
      { $unset: { directionsPreVisitHours: 1, directionsPostVisitHours: 1 } },
    );
    const lean = await User.findById(ada.userId).lean();
    expect(lean.directionsPreVisitHours).toBeUndefined();
    expect(lean.directionsPostVisitHours).toBeUndefined();

    const again = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(again.body.directionsPreVisitHours).toBe(2);
    expect(again.body.directionsPostVisitHours).toBe(6);

    const relogin = await request(app)
      .post('/api/auth/login')
      .send({ email: 'ada-post@example.com', password: 'password1' });
    expect(relogin.status).toBe(200);
    expect(relogin.body.user.directionsPreVisitHours).toBe(2);
    expect(relogin.body.user.directionsPostVisitHours).toBe(6);
  });

  test('the profile accepts a whole number and rejects anything else', async () => {
    const ada = await registerAndLogin('ada-post-save@example.com');
    const saved = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ directionsPreVisitHours: 5, directionsPostVisitHours: 8 });
    expect(saved.status).toBe(200);
    expect(saved.body.user.directionsPreVisitHours).toBe(5);
    expect(saved.body.user.directionsPostVisitHours).toBe(8);

    const zero = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ directionsPostVisitHours: 0 });
    expect(zero.status).toBe(200);
    expect(zero.body.user.directionsPostVisitHours).toBe(0);

    const negative = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ directionsPreVisitHours: -1 });
    expect(negative.status).toBe(400);
    expect(negative.body.message).toBe(
      'directionsPreVisitHours must be a whole number of hours',
    );

    const fraction = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ directionsPostVisitHours: 1.5 });
    expect(fraction.status).toBe(400);
    expect((await User.findById(ada.userId)).directionsPreVisitHours).toBe(5);
    expect((await User.findById(ada.userId)).directionsPostVisitHours).toBe(0);
  });

  test('a new plan has no override, and the owner or collaborator can set or clear one', async () => {
    const ada = await registerAndLogin('ada-plan-post@example.com');
    const grace = await registerAndLogin('grace-plan-post@example.com');
    const alan = await registerAndLogin('alan-plan-post@example.com');
    const created = await createPlan(ada.token);
    expect(created.directionsPreVisitHours).toBeUndefined();
    expect(created.directionsPostVisitHours).toBeUndefined();
    const planId = created._id;
    const storedNew = await Plan.findById(planId).lean();
    expect(storedNew.directionsPostVisitHours).toBeUndefined();

    await acceptRole(
      ada.token,
      grace.token,
      planId,
      'grace-plan-post@example.com',
      'Collaborator',
    );
    await acceptRole(
      ada.token,
      alan.token,
      planId,
      'alan-plan-post@example.com',
      'Guest',
    );

    const guest = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send({ directionsPostVisitHours: 1 });
    expect(guest.status).toBe(403);
    expect((await Plan.findById(planId).lean()).directionsPostVisitHours).toBeUndefined();

    const owner = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ directionsPreVisitHours: 3, directionsPostVisitHours: 4 });
    expect(owner.status).toBe(200);
    expect(owner.body.plan.directionsPreVisitHours).toBe(3);
    expect(owner.body.plan.directionsPostVisitHours).toBe(4);

    const collaborator = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send({ directionsPostVisitHours: 0 });
    expect(collaborator.status).toBe(200);
    expect(collaborator.body.plan.directionsPostVisitHours).toBe(0);

    const fraction = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ directionsPostVisitHours: 2.5 });
    expect(fraction.status).toBe(400);
    expect(fraction.body.message).toBe(
      'Directions hours must be a whole number',
    );
    expect((await Plan.findById(planId).lean()).directionsPostVisitHours).toBe(0);

    const cleared = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ directionsPreVisitHours: null, directionsPostVisitHours: null });
    expect(cleared.status).toBe(200);
    expect(cleared.body.plan.directionsPreVisitHours).toBeUndefined();
    expect(cleared.body.plan.directionsPostVisitHours).toBeUndefined();
    expect((await Plan.findById(planId).lean()).directionsPostVisitHours).toBeUndefined();

    const copied = await request(app)
      .post(`/api/plans/${planId}/copy`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ name: 'Paris copy' });
    expect(copied.status).toBe(201);
    expect(copied.body.plan.directionsPreVisitHours).toBeUndefined();
    expect(copied.body.plan.directionsPostVisitHours).toBeUndefined();
    await Plan.deleteOne({ _id: copied.body.plan._id });
    await PlanUser.deleteMany({ planId: copied.body.plan._id });

    await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ directionsPreVisitHours: 1, directionsPostVisitHours: 9 });
    const kept = await request(app)
      .post(`/api/plans/${planId}/copy`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ name: 'Paris kept' });
    expect(kept.status).toBe(201);
    expect(kept.body.plan.directionsPreVisitHours).toBe(1);
    expect(kept.body.plan.directionsPostVisitHours).toBe(9);
  });
});
