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
const {
  buildDistributionList,
  distributionFormat,
  distributionGuests,
} = require('../utils/distributionList');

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
  const invite = await request(app)
    .post(`/api/plans/${planId}/invite`)
    .set('Authorization', `Bearer ${ownerToken}`)
    .send({ email, role });
  expect(invite.status).toBe(201);
  const accepted = await request(app)
    .post(`/api/invites/invitations/${invite.body.invitation._id}/respond`)
    .set('Authorization', `Bearer ${memberToken}`)
    .send({ status: 'accepted' });
  expect(accepted.status).toBe(200);
}

async function acceptedTrip() {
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
  const pending = await request(app)
    .post(`/api/plans/${planId}/invite`)
    .set('Authorization', `Bearer ${ada.token}`)
    .send({ email: 'eve@example.com', role: 'Guest' });
  expect(pending.status).toBe(201);
  return { ada, grace, alan, planId };
}

function listFor(token, planId, format, includeGuests) {
  const params = new URLSearchParams();
  if (format != null) params.set('format', format);
  if (includeGuests != null) params.set('includeGuests', includeGuests);
  const query = params.toString();
  const path = `/api/plans/${planId}/distribution-list`;
  const req = request(app).get(query ? `${path}?${query}` : path);
  if (token) req.set('Authorization', `Bearer ${token}`);
  return req;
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

describe('distribution list text', () => {
  test('keeps role order and drops blanks, duplicates, and unknown roles', () => {
    const list = buildDistributionList([
      { email: '  ', role: 'Guest', firstName: 'No', lastName: 'Mail' },
      { email: 'alan@example.com', role: 'Guest', firstName: 'Alan', lastName: 'Turing' },
      { email: 'Alan@Example.com', role: 'Owner', firstName: 'Other', lastName: 'Alan' },
      { email: 'grace@example.com', role: 'Collaborator', firstName: 'Grace', lastName: 'Hopper' },
      { email: 'pat@example.com', role: 'Stranger', firstName: 'Pat', lastName: 'Lee' },
    ], 'trip');
    expect(list.emails).toEqual(['grace@example.com', 'alan@example.com']);
    expect(list.labeled).toBe(
      'Grace Hopper (Co-Planner) <grace@example.com>, Alan Turing (Attendee) <alan@example.com>',
    );
  });

  test('uses event labels and rejects an unknown format', () => {
    const list = buildDistributionList([
      { email: 'ada@example.com', role: 'Owner', firstName: 'Ada', lastName: 'Lovelace' },
      { email: 'grace@example.com', role: 'Collaborator', firstName: 'Grace', lastName: 'Hopper' },
      { email: 'alan@example.com', role: 'Guest', firstName: 'Alan', lastName: 'Turing' },
    ], 'plan');
    expect(list.labeled).toBe(
      'Ada Lovelace (Host) <ada@example.com>, Grace Hopper (Planner) <grace@example.com>, Alan Turing (Guest) <alan@example.com>',
    );
    const eventWord = buildDistributionList([
      { email: 'ada@example.com', role: 'Owner', firstName: 'Ada', lastName: 'Lovelace' },
      { email: 'alan@example.com', role: 'Guest', firstName: 'Alan', lastName: 'Turing' },
    ], 'event');
    expect(eventWord.labeled).toBe(
      'Ada Lovelace (Host) <ada@example.com>, Alan Turing (Guest) <alan@example.com>',
    );
    const missingType = buildDistributionList([
      { email: 'alan@example.com', role: 'Guest', firstName: 'Alan', lastName: 'Turing' },
    ], '');
    expect(missingType.labeled).toBe('Alan Turing (Attendee) <alan@example.com>');
    expect(distributionFormat({}).format).toBe('plain');
    expect(distributionFormat({ format: '' }).format).toBe('plain');
    expect(distributionFormat({ format: 'labeled' }).format).toBe('labeled');
    expect(distributionFormat({ format: 'nope' }).error).toBe('Format must be plain or labeled');
    expect(distributionGuests({}).includeGuests).toBe(true);
    expect(distributionGuests({ includeGuests: '' }).includeGuests).toBe(true);
    expect(distributionGuests({ includeGuests: 'false' }).includeGuests).toBe(false);
    expect(distributionGuests({ includeGuests: 'nope' }).error).toBe(
      'includeGuests must be true or false',
    );

    const withoutGuests = buildDistributionList([
      { email: 'ada@example.com', role: 'Owner', firstName: 'Ada', lastName: 'Lovelace' },
      { email: 'alan@example.com', role: 'Wanderer', firstName: 'Alan', lastName: 'Turing' },
      { email: 'grace@example.com', role: 'Collaborator', firstName: 'Grace', lastName: 'Hopper' },
    ], 'plan', { includeGuests: false });
    expect(withoutGuests.emails).toEqual(['ada@example.com', 'grace@example.com']);
    expect(withoutGuests.labeled).toBe(
      'Ada Lovelace (Host) <ada@example.com>, Grace Hopper (Planner) <grace@example.com>',
    );
  });
});

describe('GET /api/plans/:planId/distribution-list', () => {
  test('no token is 401 and an outsider or Guest is 403', async () => {
    const { ada, alan, planId } = await acceptedTrip();
    const eve = await registerAndLogin({
      firstName: 'Eve',
      lastName: 'Example',
      email: 'eve.member@example.com',
    });

    const missing = await listFor(null, planId);
    expect(missing.status).toBe(401);

    const outsider = await listFor(eve.token, planId);
    expect(outsider.status).toBe(403);
    expect(outsider.body.msg).toBe('Access denied: Not a plan participant');

    const guest = await listFor(alan.token, planId);
    expect(guest.status).toBe(403);
    expect(guest.body.msg).toBe('Access denied: insufficient plan role');

    const owner = await listFor(ada.token, planId);
    expect(owner.status).toBe(200);
  });

  test('leaves out the requester and pending invites', async () => {
    const { ada, grace, planId } = await acceptedTrip();
    await User.updateOne(
      { _id: grace.userId },
      { $set: { email: 'Grace@Example.com' } },
    );

    const owner = await listFor(ada.token, planId);
    expect(owner.status).toBe(200);
    expect(owner.body.emails).toEqual(['Grace@Example.com', 'alan@example.com']);
    expect(owner.body.emails).not.toContain('ada@example.com');
    expect(owner.body.emails).not.toContain('eve@example.com');
    expect(owner.body.labeled).toBe(
      'Grace Hopper (Co-Planner) <Grace@Example.com>, Alan Turing (Attendee) <alan@example.com>',
    );

    const collaborator = await listFor(grace.token, planId, 'labeled');
    expect(collaborator.status).toBe(200);
    expect(collaborator.body.emails).toEqual(['ada@example.com', 'alan@example.com']);
    expect(collaborator.body.emails).not.toContain('Grace@Example.com');
    expect(collaborator.body.labeled).toBe(
      'Ada Lovelace (Organizer) <ada@example.com>, Alan Turing (Attendee) <alan@example.com>',
    );
  });

  test('a lone owner gets an empty list', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const planId = await createPlan(ada.token);
    const res = await listFor(ada.token, planId);
    expect(res.status).toBe(200);
    expect(res.body.emails).toEqual([]);
    expect(res.body.labeled).toBe('');
  });

  test('a bad format is 400 and labeled still returns both fields', async () => {
    const { ada, planId } = await acceptedTrip();

    const bad = await listFor(ada.token, planId, 'nope');
    expect(bad.status).toBe(400);
    expect(bad.body.message).toBe('Format must be plain or labeled');

    const labeled = await listFor(ada.token, planId, 'labeled');
    expect(labeled.status).toBe(200);
    expect(labeled.body.emails).toEqual(['grace@example.com', 'alan@example.com']);
    expect(labeled.body.labeled).toContain('(Co-Planner)');
    expect(labeled.body.labeled).toContain('(Attendee)');
  });

  test('an event plan uses Host, Planner, and Guest', async () => {
    const { ada, grace, planId } = await acceptedTrip();
    const updated = await request(app)
      .put(`/api/plans/${planId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ type: 'plan', location: 'Hall' });
    expect(updated.status).toBe(200);

    const res = await listFor(grace.token, planId);
    expect(res.status).toBe(200);
    expect(res.body.emails).toEqual(['ada@example.com', 'alan@example.com']);
    expect(res.body.labeled).toBe(
      'Ada Lovelace (Host) <ada@example.com>, Alan Turing (Guest) <alan@example.com>',
    );

    const withoutGuests = await listFor(grace.token, planId, null, 'false');
    expect(withoutGuests.status).toBe(200);
    expect(withoutGuests.body.emails).toEqual(['ada@example.com']);
    expect(withoutGuests.body.labeled).toBe('Ada Lovelace (Host) <ada@example.com>');
  });

  test('includeGuests false leaves attendees off the trip list', async () => {
    const { ada, planId } = await acceptedTrip();

    const included = await listFor(ada.token, planId, 'plain', 'true');
    expect(included.status).toBe(200);
    expect(included.body.emails).toEqual(['grace@example.com', 'alan@example.com']);

    const excluded = await listFor(ada.token, planId, 'labeled', 'false');
    expect(excluded.status).toBe(200);
    expect(excluded.body.emails).toEqual(['grace@example.com']);
    expect(excluded.body.labeled).toBe(
      'Grace Hopper (Co-Planner) <grace@example.com>',
    );

    const bad = await listFor(ada.token, planId, null, 'nope');
    expect(bad.status).toBe(400);
    expect(bad.body.message).toBe('includeGuests must be true or false');
  });
});
