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

async function registerAndLogin(email, firstName = 'Ada') {
  await allowRegister(email);
  const registerRes = await request(app)
    .post('/api/auth/register')
    .send({
      firstName,
      lastName: 'Lovelace',
      email,
      password: 'password1',
      termsAccepted: true
    });
  await clearRegisterInvite(email);
  expect(registerRes.status).toBe(201);
  const loginRes = await request(app)
    .post('/api/auth/login')
    .send({ email, password: 'password1' });
  expect(loginRes.status).toBe(200);
  return loginRes.body.token;
}

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set('Authorization', `Bearer ${token}`)
    .send({
      type: 'trip',
      name: 'Paris trip',
      destination: 'Paris',
      timeZone: 'UTC',
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

async function createActivity(token, planId, fields) {
  const res = await request(app)
    .post('/api/activities')
    .set('Authorization', `Bearer ${token}`)
    .send({ type: 'dining', planId, ...fields });
  expect(res.status).toBe(201);
  return res.body;
}

async function acceptGuest(ownerToken, guestToken, planId, email) {
  const inviteRes = await request(app)
    .post(`/api/plans/${planId}/invite`)
    .set('Authorization', `Bearer ${ownerToken}`)
    .send({ email, role: 'Guest' });
  expect(inviteRes.status).toBe(201);
  const acceptRes = await request(app)
    .post(`/api/invites/invitations/${inviteRes.body.invitation._id}/respond`)
    .set('Authorization', `Bearer ${guestToken}`)
    .send({ status: 'accepted' });
  expect(acceptRes.status).toBe(200);
}

function warningsOf(body) {
  return body && Array.isArray(body.warnings) ? body.warnings : null;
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

describe('GET /api/plans/:planId/warnings', () => {
  test('an overlapping pair warns both activities and a separated pair does not', async () => {
    const token = await registerAndLogin('ada-warn-overlap@example.com');
    const planId = await createPlan(token);
    const later = await createActivity(token, planId, {
      name: 'Museum visit',
      startTime: '2030-06-01T11:00:00.000Z',
      endTime: '2030-06-01T13:00:00.000Z',
    });
    const earlier = await createActivity(token, planId, {
      name: 'Lunch',
      startTime: '2030-06-01T10:00:00.000Z',
      endTime: '2030-06-01T12:00:00.000Z',
    });
    await createActivity(token, planId, { name: 'Note' });

    const overlapping = await request(app)
      .get(`/api/plans/${planId}/warnings`)
      .set('Authorization', `Bearer ${token}`);

    expect(overlapping.status).toBe(200);
    const warnings = warningsOf(overlapping.body);
    expect(warnings).toEqual([
      {
        type: 'overlap',
        activityId: String(earlier._id),
        otherActivityId: String(later._id),
        message: 'Overlaps with Museum visit',
        severity: 'warning',
      },
      {
        type: 'overlap',
        activityId: String(later._id),
        otherActivityId: String(earlier._id),
        message: 'Overlaps with Lunch',
        severity: 'warning',
      },
    ]);

    const quietId = await createPlan(token);
    await createActivity(token, quietId, {
      name: 'Morning',
      startTime: '2030-06-02T10:00:00.000Z',
      endTime: '2030-06-02T12:00:00.000Z',
    });
    await createActivity(token, quietId, {
      name: 'Afternoon',
      startTime: '2030-06-02T12:00:00.000Z',
      endTime: '2030-06-02T14:00:00.000Z',
    });
    const quiet = await request(app)
      .get(`/api/plans/${quietId}/warnings`)
      .set('Authorization', `Bearer ${token}`);
    expect(quiet.status).toBe(200);
    expect(quiet.body).toEqual({ warnings: [] });
  });

  test('a Place ID pair with less than 30 minutes warns, and 30 minutes does not', async () => {
    const token = await registerAndLogin('ada-warn-gap@example.com');
    const planId = await createPlan(token);
    const museum = await createActivity(token, planId, {
      name: 'Museum',
      googlePlaceId: 'place-museum',
      startTime: '2030-06-01T10:00:00.000Z',
      endTime: '2030-06-01T11:00:00.000Z',
    });
    const dinner = await createActivity(token, planId, {
      name: 'Dinner',
      googlePlaceId: 'place-dinner',
      startTime: '2030-06-01T11:15:00.000Z',
      endTime: '2030-06-01T12:00:00.000Z',
    });
    await createActivity(token, planId, {
      name: 'Gallery',
      googlePlaceId: 'place-gallery',
      startTime: '2030-06-01T12:30:00.000Z',
      endTime: '2030-06-01T13:30:00.000Z',
    });
    await createActivity(token, planId, {
      name: 'Walk',
      startTime: '2030-06-01T11:05:00.000Z',
      endTime: '2030-06-01T11:10:00.000Z',
    });

    const found = await request(app)
      .get(`/api/plans/${planId}/warnings`)
      .set('Authorization', `Bearer ${token}`);

    expect(found.status).toBe(200);
    expect(found.body.warnings).toEqual([
      {
        type: 'tight_connection',
        activityId: String(museum._id),
        otherActivityId: String(dinner._id),
        message: 'Only 15 min before Dinner — may be tight',
        severity: 'warning',
      },
      {
        type: 'tight_connection',
        activityId: String(dinner._id),
        otherActivityId: String(museum._id),
        message: 'Only 15 min after Museum — may be tight',
        severity: 'warning',
      },
    ]);
  });

  test('a guest can read warnings and a non-member cannot', async () => {
    const owner = await registerAndLogin('ada-warn-guest@example.com');
    const planId = await createPlan(owner);
    await createActivity(owner, planId, {
      name: 'Lunch',
      startTime: '2030-06-01T10:00:00.000Z',
      endTime: '2030-06-01T12:00:00.000Z',
    });
    await createActivity(owner, planId, {
      name: 'Museum visit',
      startTime: '2030-06-01T11:00:00.000Z',
      endTime: '2030-06-01T13:00:00.000Z',
    });
    const guest = await registerAndLogin('gus-warn@example.com', 'Gus');
    await acceptGuest(owner, guest, planId, 'gus-warn@example.com');
    const stranger = await registerAndLogin('alan-warn@example.com', 'Alan');

    const seen = await request(app)
      .get(`/api/plans/${planId}/warnings`)
      .set('Authorization', `Bearer ${guest}`);
    expect(seen.status).toBe(200);
    expect(seen.body.warnings).toHaveLength(2);
    expect(seen.body.warnings.every((row) => row.type === 'overlap')).toBe(true);

    const denied = await request(app)
      .get(`/api/plans/${planId}/warnings`)
      .set('Authorization', `Bearer ${stranger}`);
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Not authorized to read plan');
  });

  test('a checked stay hides overlaps with activities inside it', async () => {
    const token = await registerAndLogin('ada-warn-stay@example.com');
    const planId = await createPlan(token);
    const hotel = await createActivity(token, planId, {
      type: 'lodging',
      name: 'Harbor Inn',
      startTime: '2030-06-01T15:00:00.000Z',
      endTime: '2030-06-04T11:00:00.000Z',
    });
    const dinner = await createActivity(token, planId, {
      name: 'Dinner',
      startTime: '2030-06-02T19:00:00.000Z',
      endTime: '2030-06-02T21:00:00.000Z',
    });

    const first = await request(app)
      .get(`/api/plans/${planId}/warnings`)
      .set('Authorization', `Bearer ${token}`);
    expect(first.status).toBe(200);
    expect(first.body.warnings).toEqual(expect.arrayContaining([
      expect.objectContaining({
        type: 'overlap',
        activityId: String(hotel._id),
        otherActivityId: String(dinner._id),
      }),
      expect.objectContaining({
        type: 'overlap',
        activityId: String(dinner._id),
        otherActivityId: String(hotel._id),
      }),
    ]));

    const checked = await request(app)
      .put(`/api/activities/${hotel._id}`)
      .set('Authorization', `Bearer ${token}`)
      .send({ ignoreOverlaps: true });
    expect(checked.status).toBe(200);
    expect(checked.body.ignoreOverlaps).toBe(true);

    const quiet = await request(app)
      .get(`/api/plans/${planId}/warnings`)
      .set('Authorization', `Bearer ${token}`);
    expect(quiet.status).toBe(200);
    expect(quiet.body.warnings).toEqual([]);

    const reloaded = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set('Authorization', `Bearer ${token}`);
    const saved = (reloaded.body.events || []).find((event) => event._id === hotel._id);
    expect(saved.ignoreOverlaps).toBe(true);
  });

  test('two stays and activities outside the stay still warn', async () => {
    const token = await registerAndLogin('ada-warn-stays@example.com');
    const planId = await createPlan(token);
    const firstHotel = await createActivity(token, planId, {
      type: 'lodging',
      name: 'Harbor Inn',
      ignoreOverlaps: true,
      startTime: '2030-06-01T15:00:00.000Z',
      endTime: '2030-06-04T11:00:00.000Z',
    });
    const secondHotel = await createActivity(token, planId, {
      type: 'lodging',
      name: 'City Hotel',
      ignoreOverlaps: true,
      startTime: '2030-06-03T15:00:00.000Z',
      endTime: '2030-06-05T11:00:00.000Z',
    });
    const lunch = await createActivity(token, planId, {
      name: 'Lunch',
      startTime: '2030-06-02T12:00:00.000Z',
      endTime: '2030-06-02T13:00:00.000Z',
    });
    const lateTour = await createActivity(token, planId, {
      name: 'Late tour',
      startTime: '2030-06-02T12:30:00.000Z',
      endTime: '2030-06-02T14:00:00.000Z',
    });
    const checkoutWalk = await createActivity(token, planId, {
      name: 'Checkout walk',
      startTime: '2030-06-04T10:00:00.000Z',
      endTime: '2030-06-04T12:00:00.000Z',
    });

    const found = await request(app)
      .get(`/api/plans/${planId}/warnings`)
      .set('Authorization', `Bearer ${token}`);
    expect(found.status).toBe(200);
    const pairs = found.body.warnings
      .filter((row) => row.type === 'overlap')
      .map((row) => [row.activityId, row.otherActivityId].sort().join(':'));
    expect(pairs).toEqual(expect.arrayContaining([
      [String(firstHotel._id), String(secondHotel._id)].sort().join(':'),
      [String(lunch._id), String(lateTour._id)].sort().join(':'),
      [String(firstHotel._id), String(checkoutWalk._id)].sort().join(':'),
    ]));
    expect(pairs).not.toEqual(expect.arrayContaining([
      [String(firstHotel._id), String(lunch._id)].sort().join(':'),
    ]));
  });

  test('a guest sees the ignored stay without the warning and cannot change it', async () => {
    const owner = await registerAndLogin('ada-warn-stay-guest@example.com');
    const planId = await createPlan(owner);
    const cruise = await createActivity(owner, planId, {
      type: 'cruise',
      name: 'Coastal cruise',
      ignoreOverlaps: true,
      startTime: '2030-07-01T16:00:00.000Z',
      endTime: '2030-07-05T09:00:00.000Z',
      origin: 'Miami',
      destination: 'Nassau',
    });
    await createActivity(owner, planId, {
      name: 'Deck lunch',
      startTime: '2030-07-02T12:00:00.000Z',
      endTime: '2030-07-02T13:00:00.000Z',
    });
    const guest = await registerAndLogin('gus-warn-stay@example.com', 'Gus');
    await acceptGuest(owner, guest, planId, 'gus-warn-stay@example.com');

    const seen = await request(app)
      .get(`/api/plans/${planId}/warnings`)
      .set('Authorization', `Bearer ${guest}`);
    expect(seen.status).toBe(200);
    expect(seen.body.warnings).toEqual([]);

    const denied = await request(app)
      .put(`/api/activities/${cruise._id}`)
      .set('Authorization', `Bearer ${guest}`)
      .send({ ignoreOverlaps: false });
    expect(denied.status).toBe(403);

    const stored = await Event.findById(cruise._id).lean();
    expect(stored.ignoreOverlaps).toBe(true);
  });
});
