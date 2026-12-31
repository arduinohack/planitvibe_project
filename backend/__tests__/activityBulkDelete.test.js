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

jest.setTimeout(30000);

let mongo;

function bearer(token) {
  return { Authorization: `Bearer ${token}` };
}

async function registerAndLogin(email, firstName) {
  await allowRegister(email);
  const registerRes = await request(app)
    .post('/api/auth/register')
    .send({
      firstName,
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
  return { token: loginRes.body.token, userId: loginRes.body.user._id };
}

async function createPlan(token, name = 'Sydney trip') {
  const res = await request(app)
    .post('/api/plans')
    .set(bearer(token))
    .send({
      type: 'trip',
      name,
      destination: 'Sydney',
      timeZone: 'UTC',
      startDate: '2026-10-27T00:00:00.000Z',
      endDate: '2026-10-30T00:00:00.000Z',
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

async function addActivity(token, planId, name) {
  const res = await request(app)
    .post('/api/activities')
    .set(bearer(token))
    .send({
      planId,
      name,
      type: 'attraction',
      location: 'Sydney',
      startTime: '2026-10-28T10:00:00.000Z',
      endTime: '2026-10-28T11:00:00.000Z',
    });
  expect(res.status).toBe(201);
  return res.body._id;
}

async function acceptRole(ownerToken, memberToken, planId, email, role) {
  const inviteRes = await request(app)
    .post(`/api/plans/${planId}/invite`)
    .set(bearer(ownerToken))
    .send({ email, role });
  expect(inviteRes.status).toBe(201);
  const acceptRes = await request(app)
    .post(`/api/invites/invitations/${inviteRes.body.invitation._id}/respond`)
    .set(bearer(memberToken))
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
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('bulk activity delete', () => {
  test('an owner can delete the selected activities and each delete is recorded', async () => {
    const owner = await registerAndLogin('ada-bulk-delete@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    const first = await addActivity(owner.token, planId, 'Museum');
    const second = await addActivity(owner.token, planId, 'Garden');
    const kept = await addActivity(owner.token, planId, 'Lunch');

    const removed = await request(app)
      .post('/api/activities/bulk-delete')
      .set(bearer(owner.token))
      .send({ planId, activityIds: [first, second] });
    expect(removed.status).toBe(200);
    expect(removed.body.deleted).toEqual([first, second]);
    expect(await Event.findById(first)).toBeNull();
    expect(await Event.findById(second)).toBeNull();
    expect(await Event.findById(kept)).not.toBeNull();
    expect(await ActivityRevision.countDocuments({ eventId: first, action: 'delete' })).toBe(1);
    expect(await ActivityRevision.countDocuments({ eventId: second, action: 'delete' })).toBe(1);
    expect(await ActivityRevision.countDocuments({ eventId: kept, action: 'delete' })).toBe(0);
  });

  test('a collaborator can delete a selection and a guest cannot', async () => {
    const owner = await registerAndLogin('ada-bulk-collab@example.com', 'Ada');
    const collaborator = await registerAndLogin('grace-bulk-collab@example.com', 'Grace');
    const guest = await registerAndLogin('gus-bulk-guest@example.com', 'Gus');
    const planId = await createPlan(owner.token);
    await acceptRole(owner.token, collaborator.token, planId, 'grace-bulk-collab@example.com', 'Collaborator');
    await acceptRole(owner.token, guest.token, planId, 'gus-bulk-guest@example.com', 'Guest');
    const first = await addActivity(owner.token, planId, 'Museum');
    const second = await addActivity(owner.token, planId, 'Garden');

    const guestDelete = await request(app)
      .post('/api/activities/bulk-delete')
      .set(bearer(guest.token))
      .send({ planId, activityIds: [first, second] });
    expect(guestDelete.status).toBe(403);
    expect(await Event.findById(first)).not.toBeNull();

    const removed = await request(app)
      .post('/api/activities/bulk-delete')
      .set(bearer(collaborator.token))
      .send({ planId, activityIds: [first] });
    expect(removed.status).toBe(200);
    expect(await Event.findById(first)).toBeNull();
    expect(await Event.findById(second)).not.toBeNull();
  });

  test('a linked activity is skipped and the source activity stays', async () => {
    const owner = await registerAndLogin('ada-bulk-link@example.com', 'Ada');
    const guest = await registerAndLogin('gus-bulk-link@example.com', 'Gus');
    const sourceId = await createPlan(owner.token, 'Source trip');
    await acceptRole(owner.token, guest.token, sourceId, 'gus-bulk-link@example.com', 'Guest');
    const linkedId = await addActivity(owner.token, sourceId, 'Source museum');
    const linkRes = await request(app)
      .post(`/api/plans/${sourceId}/link`)
      .set(bearer(guest.token))
      .send({ activityIds: [linkedId] });
    expect(linkRes.status).toBe(201);
    const personalId = linkRes.body.plan._id;
    const ownId = await addActivity(guest.token, personalId, 'Own lunch');

    const removed = await request(app)
      .post('/api/activities/bulk-delete')
      .set(bearer(guest.token))
      .send({ planId: personalId, activityIds: [ownId, linkedId] });
    expect(removed.status).toBe(200);
    expect(removed.body.deleted).toEqual([ownId]);
    expect(removed.body.skipped).toEqual([{ id: linkedId, reason: 'linked' }]);
    expect(removed.body.message).toBe('Linked activities were not deleted.');
    expect(await Event.findById(ownId)).toBeNull();
    expect(await Event.findById(linkedId)).not.toBeNull();
  });

  test('single-activity delete still removes one activity', async () => {
    const owner = await registerAndLogin('ada-bulk-single@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    const activityId = await addActivity(owner.token, planId, 'Museum');
    const removed = await request(app)
      .delete(`/api/activities/${activityId}`)
      .set(bearer(owner.token));
    expect(removed.status).toBe(200);
    expect(await Event.findById(activityId)).toBeNull();
    expect(await ActivityRevision.countDocuments({ eventId: activityId, action: 'delete' })).toBe(1);
  });
});
