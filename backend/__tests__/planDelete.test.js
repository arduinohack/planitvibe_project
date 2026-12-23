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
const ActivityRevision = require('../models/ActivityRevision');
const SupportLog = require('../models/SupportLog');
const { DELETE_MESSAGE } = require('../utils/planAccess');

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

async function addActivity(token, planId, name, startTime) {
  const res = await request(app)
    .post('/api/activities')
    .set('Authorization', `Bearer ${token}`)
    .send({
      name,
      type: 'dining',
      planId,
      startTime,
      endTime: startTime,
    });
  expect(res.status).toBe(201);
  return res.body._id || res.body.id;
}

async function endAccess(userId) {
  const started = new Date(Date.now() - 15 * 24 * 60 * 60 * 1000);
  const ended = new Date(Date.now() - 60 * 60 * 1000);
  await User.updateOne(
    { _id: userId },
    {
      $set: {
        plusActive: false,
        trialStartedAt: started,
        trialEndsAt: ended,
      },
    },
  );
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
    ActivityRevision.deleteMany({}),
    SupportLog.deleteMany({}),
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('owner plan delete', () => {
  test('the owner can delete a plan that is not shared', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);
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
    expect(await ActivityRevision.countDocuments({ planId })).toBe(1);
    await Invitation.create({
      _id: 'invite-old',
      planId,
      userId: 'someone-else',
      invitedBy: ada.userId,
      role: 'Guest',
      status: 'rejected',
    });
    await SupportLog.create({
      level: 'info',
      event: 'Note',
      actorUserId: ada.userId,
      planId,
      message: 'remove me',
    });

    const removed = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(removed.status).toBe(200);
    expect(removed.body.message).toBe('Plan deleted');

    expect(await User.findById(ada.userId)).not.toBeNull();
    expect(await Plan.findById(planId)).toBeNull();
    expect(await Event.countDocuments({ planId })).toBe(0);
    expect(await ActivityRevision.countDocuments({ planId })).toBe(0);
    expect(await Invitation.countDocuments({ planId })).toBe(0);
    expect(await PlanUser.countDocuments({ planId })).toBe(0);
    expect(await SupportLog.findOne({ event: 'Note', planId })).toBeNull();
  });

  test('a collaborator cannot delete the plan', async () => {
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

    const denied = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${grace.token}`);
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only the Owner can delete a plan');
    expect(await Plan.findById(planId)).not.toBeNull();
    expect(await PlanUser.countDocuments({ planId })).toBe(2);
  });

  test('another member blocks owner delete and nothing is written', async () => {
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
    await acceptRole(ada.token, alan.token, planId, 'alan@example.com', 'Collaborator');
    await SupportLog.create({
      level: 'info',
      event: 'Note',
      actorUserId: ada.userId,
      planId,
      message: 'keep me',
    });

    const before = {
      plans: await Plan.countDocuments(),
      members: await PlanUser.countDocuments({ planId }),
      events: await Event.countDocuments({ planId }),
      revisions: await ActivityRevision.countDocuments({ planId }),
    };

    const denied = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(denied.status).toBe(409);
    expect(denied.body.message).toBe('Plan is still shared with someone else');
    expect(denied.body.people).toEqual([
      expect.objectContaining({
        userId: alan.userId,
        email: 'alan@example.com',
        firstName: 'Alan',
        lastName: 'Turing',
        role: 'Collaborator',
      }),
    ]);
    expect(denied.body.invites).toEqual([]);

    expect(await Plan.findById(planId)).not.toBeNull();
    expect(await Event.findById(dinner.body._id || dinner.body.id)).not.toBeNull();
    expect((await PlanUser.findOne({ planId, userId: ada.userId })).role).toBe('Owner');
    expect((await PlanUser.findOne({ planId, userId: alan.userId })).role).toBe('Collaborator');
    expect(await SupportLog.findOne({ event: 'Note', planId })).not.toBeNull();
    expect(await Plan.countDocuments()).toBe(before.plans);
    expect(await PlanUser.countDocuments({ planId })).toBe(before.members);
    expect(await Event.countDocuments({ planId })).toBe(before.events);
    expect(await ActivityRevision.countDocuments({ planId })).toBe(before.revisions);
    expect(await User.findById(ada.userId)).not.toBeNull();
    expect(await User.findById(alan.userId)).not.toBeNull();
  });

  test('a pending invitation blocks owner delete', async () => {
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
    const inviteRes = await request(app)
      .post(`/api/plans/${planId}/invite`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ email: 'alan@example.com', role: 'Guest' });
    expect(inviteRes.status).toBe(201);

    const denied = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(denied.status).toBe(409);
    expect(denied.body.people).toEqual([]);
    expect(denied.body.invites).toEqual([
      expect.objectContaining({
        email: 'alan@example.com',
        role: 'Guest',
        status: 'pending',
      }),
    ]);
    expect(await Plan.findById(planId)).not.toBeNull();
    expect(await Invitation.countDocuments({ planId, status: 'pending' })).toBe(1);
  });

  test('an unknown plan is 404', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const missing = await request(app)
      .delete('/api/plans/missing-plan')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(missing.status).toBe(404);
    expect(missing.body.message).toBe('Plan not found');
  });

  test('delete without a token is 401', async () => {
    const missing = await request(app).delete('/api/plans/missing-plan');
    expect(missing.status).toBe(401);
    expect(missing.body.message).toBe('No token, authorization denied');
  });

  test('a guest cannot delete an ordinary plan they do not own', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const sam = await registerAndLogin({
      firstName: 'Sam',
      lastName: 'Guest',
      email: 'sam@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, sam.token, planId, 'sam@example.com', 'Guest');

    const denied = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${sam.token}`);
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only the Owner can delete a plan');
    expect(await Plan.findById(planId)).not.toBeNull();
  });

  test('a non-member cannot delete a plan', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const otto = await registerAndLogin({
      firstName: 'Otto',
      lastName: 'Outsider',
      email: 'otto@example.com',
    });
    const planId = await createPlan(ada.token);

    const denied = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${otto.token}`);
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only the Owner can delete a plan');
    expect(await Plan.findById(planId)).not.toBeNull();
  });

  test('an owner deleting an ordinary plan after the trial is 402', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);
    await endAccess(ada.userId);

    const denied = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(denied.status).toBe(402);
    expect(denied.body.message).toBe(DELETE_MESSAGE);
    expect(await Plan.findById(planId)).not.toBeNull();
  });
});

describe('linked plan owner delete', () => {
  test('a guest who owns a linked plan can delete it after the trial', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const sam = await registerAndLogin({
      firstName: 'Sam',
      lastName: 'Guest',
      email: 'sam@example.com',
    });
    const other = await registerAndLogin({
      firstName: 'Gus',
      lastName: 'Guest',
      email: 'gus@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, sam.token, planId, 'sam@example.com', 'Guest');
    await acceptRole(ada.token, other.token, planId, 'gus@example.com', 'Guest');
    const lunchId = await addActivity(ada.token, planId, 'Lunch', '2026-07-02T12:00:00.000Z');
    const dinnerId = await addActivity(ada.token, planId, 'Dinner', '2026-07-03T19:00:00.000Z');

    const linked = await request(app)
      .post(`/api/plans/${planId}/link`)
      .set('Authorization', `Bearer ${sam.token}`)
      .send({ activityIds: [lunchId, dinnerId] });
    expect(linked.status).toBe(201);
    const personalId = linked.body.plan._id;
    const noteId = await addActivity(sam.token, personalId, 'Note', '2026-06-01T08:00:00.000Z');
    expect(await ActivityRevision.countDocuments({ planId: personalId })).toBe(1);
    await Invitation.create({
      _id: 'invite-linked-old',
      planId: personalId,
      userId: 'someone-else',
      invitedBy: sam.userId,
      role: 'Guest',
      status: 'rejected',
    });
    await SupportLog.create({
      level: 'info',
      event: 'Note',
      actorUserId: sam.userId,
      planId: personalId,
      message: 'remove me',
    });
    await PlanUser.updateOne(
      { planId: personalId, userId: sam.userId },
      { $set: { role: 'Guest' } },
    );
    await endAccess(sam.userId);

    const sourceDenied = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${sam.token}`);
    expect(sourceDenied.status).toBe(403);
    expect(await Plan.findById(planId)).not.toBeNull();

    const otherDenied = await request(app)
      .delete(`/api/plans/${personalId}`)
      .set('Authorization', `Bearer ${other.token}`);
    expect(otherDenied.status).toBe(403);
    expect(otherDenied.body.message).toBe('Only the Owner can delete a plan');
    expect(await Plan.findById(personalId)).not.toBeNull();

    const ownerDenied = await request(app)
      .delete(`/api/plans/${personalId}`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(ownerDenied.status).toBe(403);
    expect(await Plan.findById(personalId)).not.toBeNull();

    const removed = await request(app)
      .delete(`/api/plans/${personalId}`)
      .set('Authorization', `Bearer ${sam.token}`);
    expect(removed.status).toBe(200);
    expect(removed.body.message).toBe('Plan deleted');

    expect(await Plan.findById(personalId)).toBeNull();
    expect(await Event.findById(noteId)).toBeNull();
    expect(await Event.countDocuments({ planId: personalId })).toBe(0);
    expect(await ActivityRevision.countDocuments({ planId: personalId })).toBe(0);
    expect(await Invitation.countDocuments({ planId: personalId })).toBe(0);
    expect(await PlanUser.countDocuments({ planId: personalId })).toBe(0);
    expect(await SupportLog.findOne({ event: 'Note', planId: personalId })).toBeNull();
    expect(await Plan.findById(planId)).not.toBeNull();
    expect(await Event.findById(lunchId)).toMatchObject({ planId, name: 'Lunch' });
    expect(await Event.findById(dinnerId)).toMatchObject({ planId, name: 'Dinner' });
    expect(await Event.countDocuments({ planId })).toBe(2);
  });

  test('a guest stored as owner of an ordinary plan still cannot skip the owner role', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);
    await PlanUser.updateOne(
      { planId, userId: ada.userId },
      { $set: { role: 'Guest' } },
    );

    const denied = await request(app)
      .delete(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`);
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only the Owner can delete a plan');
    expect(await Plan.findById(planId)).not.toBeNull();
  });
});
