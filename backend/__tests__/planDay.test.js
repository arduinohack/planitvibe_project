jest.mock('axios', () => ({
  post: jest.fn(),
  get: jest.fn(),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const axios = require('axios');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const Invitation = require('../models/Invitation');
const { Event } = require('../models/Event');
const AiUsage = require('../models/AiUsage');
const { getBalance } = require('../utils/aiCredits');
const { XAI_ENDPOINT, PLAN_DAY_TIMEOUT, namedDayStart, dayZone, fitNamedDay } = require('../utils/planDay');

jest.setTimeout(30000);

const USER_KEY = 'user-xai-key-9f3c2a7b-do-not-echo';
const SERVER_KEY = 'server-xai-key-should-be-fallback';
const DESCRIPTION = 'day from Shangri-La Sydney to Featherdale Wildlife Park then Three Sisters, include trains and walking';

let mongo;
const previousXai = process.env.XAI_API_KEY;
const previousSecret = process.env.AI_KEY_ENCRYPTION_SECRET;

function bearer(token) {
  return { Authorization: `Bearer ${token}` };
}

function modelPayload(fields) {
  return {
    status: 200,
    data: {
      output_text: JSON.stringify(fields),
    },
  };
}

function mockModel(fields) {
  axios.post.mockImplementation((url) => {
    if (url === XAI_ENDPOINT) return Promise.resolve(modelPayload(fields));
    return Promise.resolve({ status: 500, data: {} });
  });
}

function mockModels(payloads) {
  let index = 0;
  axios.post.mockImplementation((url) => {
    if (url === XAI_ENDPOINT) {
      const fields = payloads[Math.min(index, payloads.length - 1)];
      index += 1;
      return Promise.resolve(modelPayload(fields));
    }
    return Promise.resolve({ status: 500, data: {} });
  });
}

function refinedDay() {
  return {
    startTime: '2026-10-28T10:00:00.000Z',
    activities: [
      {
        type: 'train',
        name: 'Train to Featherdale',
        location: 'Sydney',
        durationMinutes: 45,
        startTime: '2026-10-28T10:00:00.000Z',
        endTime: '2026-10-28T10:45:00.000Z',
      },
      {
        type: 'attraction',
        name: 'Featherdale Wildlife Park',
        location: 'Doonside',
        durationMinutes: 90,
        startTime: '2026-10-28T11:00:00.000Z',
        endTime: '2026-10-28T12:30:00.000Z',
      },
      {
        type: 'dining',
        name: 'Lunch after Featherdale',
        location: 'Doonside',
        durationMinutes: 60,
        startTime: '2026-10-28T12:30:00.000Z',
        endTime: '2026-10-28T13:30:00.000Z',
      },
      {
        type: 'walking_or_cycling',
        name: 'Walk at Three Sisters',
        location: 'Katoomba',
        durationMinutes: 60,
        startTime: '2026-10-28T13:30:00.000Z',
        endTime: '2026-10-28T14:30:00.000Z',
      },
    ],
  };
}

function scheduledRefinedDay() {
  return [
    {
      type: 'train',
      name: 'Train to Featherdale',
      location: 'Sydney',
      durationMinutes: 45,
      startTime: '2026-10-28T10:00:00.000Z',
      endTime: '2026-10-28T10:45:00.000Z',
    },
    {
      type: 'attraction',
      name: 'Featherdale Wildlife Park',
      location: 'Doonside',
      durationMinutes: 90,
      startTime: '2026-10-28T10:45:00.000Z',
      endTime: '2026-10-28T12:15:00.000Z',
    },
    {
      type: 'dining',
      name: 'Lunch after Featherdale',
      location: 'Doonside',
      durationMinutes: 60,
      startTime: '2026-10-28T12:15:00.000Z',
      endTime: '2026-10-28T13:15:00.000Z',
    },
    {
      type: 'walking_or_cycling',
      name: 'Walk at Three Sisters',
      location: 'Katoomba',
      durationMinutes: 60,
      startTime: '2026-10-28T13:15:00.000Z',
      endTime: '2026-10-28T14:15:00.000Z',
    },
  ];
}

function xaiCalls() {
  return axios.post.mock.calls.filter((call) => call[0] === XAI_ENDPOINT);
}

function proposedDay() {
  return {
    activities: [
      {
        type: 'train',
        name: 'Train to Featherdale',
        location: 'Sydney',
        durationMinutes: 45,
        startTime: '2026-10-28T09:00:00.000Z',
        endTime: '2026-10-28T09:45:00.000Z',
      },
      {
        type: 'attraction',
        name: 'Featherdale Wildlife Park',
        location: 'Doonside',
        durationMinutes: 120,
        startTime: '2026-10-28T09:45:00.000Z',
        endTime: '2026-10-28T11:45:00.000Z',
      },
      {
        type: 'walking',
        name: 'Walk at Three Sisters',
        location: 'Katoomba',
        durationMinutes: 60,
        startTime: '2026-10-28T11:45:00.000Z',
        endTime: '2026-10-28T12:45:00.000Z',
      },
    ],
  };
}

function scheduledProposedDay() {
  return [
    {
      type: 'train',
      name: 'Train to Featherdale',
      location: 'Sydney',
      durationMinutes: 45,
      startTime: '2026-10-28T09:00:00.000Z',
      endTime: '2026-10-28T09:45:00.000Z',
    },
    {
      type: 'attraction',
      name: 'Featherdale Wildlife Park',
      location: 'Doonside',
      durationMinutes: 120,
      startTime: '2026-10-28T09:45:00.000Z',
      endTime: '2026-10-28T11:45:00.000Z',
    },
    {
      type: 'walking_or_cycling',
      name: 'Walk at Three Sisters',
      location: 'Katoomba',
      durationMinutes: 60,
      startTime: '2026-10-28T11:45:00.000Z',
      endTime: '2026-10-28T12:45:00.000Z',
    },
  ];
}

async function registerAndLogin(email, firstName) {
  await allowRegister(email);
  const registerRes = await request(app)
    .post('/api/auth/register')
    .send({ firstName, lastName: 'Lovelace', email, password: 'password1', termsAccepted: true });
  await clearRegisterInvite(email);
  expect(registerRes.status).toBe(201);
  const loginRes = await request(app)
    .post('/api/auth/login')
    .send({ email, password: 'password1' });
  expect(loginRes.status).toBe(200);
  return { token: loginRes.body.token, userId: loginRes.body.user._id };
}

async function createPlan(token, fields = {}) {
  const res = await request(app)
    .post('/api/plans')
    .set(bearer(token))
    .send({
      type: 'trip',
      name: 'Sydney trip',
      destination: 'Sydney',
      timeZone: 'UTC',
      startDate: '2026-10-27T00:00:00.000Z',
      endDate: '2026-10-30T00:00:00.000Z',
      ...fields,
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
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

async function setCredits(userId, aiCredits) {
  await User.updateOne(
    { _id: userId },
    { $set: { aiCredits, monthlyCredits: aiCredits, purchasedCredits: 0 } },
  );
}

async function addHotel(token, planId) {
  const res = await request(app)
    .post('/api/activities')
    .set(bearer(token))
    .send({
      planId,
      name: 'Shangri-La Sydney',
      type: 'lodging',
      location: 'Sydney',
      startTime: '2026-10-28T08:00:00.000Z',
      endTime: '2026-10-28T09:00:00.000Z',
    });
  expect(res.status).toBe(201);
  return res.body;
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

beforeEach(() => {
  process.env.AI_KEY_ENCRYPTION_SECRET = '0123456789abcdef0123456789abcdef';
  delete process.env.XAI_API_KEY;
  axios.post.mockReset();
  axios.get.mockReset();
  axios.get.mockRejectedValue(new Error('no maps lookup'));
});

afterEach(async () => {
  if (previousXai == null) delete process.env.XAI_API_KEY;
  else process.env.XAI_API_KEY = previousXai;
  if (previousSecret == null) delete process.env.AI_KEY_ENCRYPTION_SECRET;
  else process.env.AI_KEY_ENCRYPTION_SECRET = previousSecret;
  await Promise.all([
    User.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    Invitation.deleteMany({}),
    Event.deleteMany({}),
    AiUsage.deleteMany({}),
  ]);
});

afterAll(async () => {
  if (previousXai == null) delete process.env.XAI_API_KEY;
  else process.env.XAI_API_KEY = previousXai;
  if (previousSecret == null) delete process.env.AI_KEY_ENCRYPTION_SECRET;
  else process.env.AI_KEY_ENCRYPTION_SECRET = previousSecret;
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('Plan a day', () => {
  test('a successful proposal returns the sequence and writes nothing', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    const hotel = await addHotel(owner.token, planId);
    mockModel(proposedDay());

    const missing = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({});
    expect(missing.status).toBe(400);
    expect(missing.body.message).toBe('Description is required');

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(proposed.status).toBe(200);
    expect(proposed.body.activities).toEqual(scheduledProposedDay());
    expect(proposed.body.defaultStart).toBe('2026-10-28T09:00:00.000Z');
    expect(await Event.countDocuments({ planId })).toBe(1);
    const stored = await Event.findById(hotel._id).lean();
    expect(stored.name).toBe('Shangri-La Sydney');
    expect(new Date(stored.startTime).toISOString()).toBe('2026-10-28T08:00:00.000Z');
    expect(new Date(stored.endTime).toISOString()).toBe('2026-10-28T09:00:00.000Z');
    expect(await getBalance(owner.userId)).toBe(1);
    const calls = xaiCalls();
    expect(calls).toHaveLength(1);
    expect(calls[0][1].model).toBe('grok-4.7');
    expect(calls[0][2].timeout).toBe(PLAN_DAY_TIMEOUT);
    expect(PLAN_DAY_TIMEOUT).toBe(90000);
    expect(calls[0][1].input).toContain(DESCRIPTION);
    expect(calls[0][1].input).toContain('startTime and endTime are ISO-8601 instants.');
    expect(calls[0][1].input).toContain('2026-10-28T08:00:00.000Z');
    expect(calls[0][1].input).toContain('2026-10-28T09:00:00.000Z');
    expect(calls[0][2].headers.Authorization).toBe(`Bearer ${SERVER_KEY}`);
    const rows = await AiUsage.find({ feature: 'planDay' }).lean();
    expect(rows).toHaveLength(1);
    expect(rows[0].success).toBe(true);
    expect(rows[0].provider).toBe('server');
    expect(rows[0].usedUserKey).toBe(false);
  });

  test('a failed proposal does not deduct a credit', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-fail@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    mockModel({ activities: [] });

    const failed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(failed.status).toBe(502);
    expect(failed.body.message).toBe('No usable activities were proposed');
    expect(await getBalance(owner.userId)).toBe(2);
    expect(await Event.countDocuments({ planId })).toBe(0);
    expect(xaiCalls()).toHaveLength(1);
    const rows = await AiUsage.find({ feature: 'planDay' }).lean();
    expect(rows).toHaveLength(1);
    expect(rows[0].success).toBe(false);
  });

  test('a server key with no credits returns 402 and skips the model', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-credits@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 0);

    const blocked = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(blocked.status).toBe(402);
    expect(blocked.body).toEqual({ message: 'Insufficient AI credits' });
    expect(axios.post).not.toHaveBeenCalled();
    expect(await getBalance(owner.userId)).toBe(0);
    expect(await Event.countDocuments({ planId })).toBe(0);
  });

  test('a user key proposes without deducting credits', async () => {
    const owner = await registerAndLogin('ada-plan-day-key@example.com', 'Ada');
    const saved = await request(app)
      .put('/api/users/me/ai-settings')
      .set(bearer(owner.token))
      .send({ aiProvider: 'xai', apiKey: USER_KEY });
    expect(saved.status).toBe(200);
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 4);
    mockModel(proposedDay());

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(proposed.status).toBe(200);
    expect(proposed.body.activities).toHaveLength(3);
    expect(await getBalance(owner.userId)).toBe(4);
    expect(await Event.countDocuments({ planId })).toBe(0);
    expect(xaiCalls()[0][2].headers.Authorization).toBe(`Bearer ${USER_KEY}`);
  });

  test('a collaborator can propose and a guest cannot', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-roles@example.com', 'Ada');
    const collaborator = await registerAndLogin('cal-plan-day@example.com', 'Cal');
    const guest = await registerAndLogin('gus-plan-day@example.com', 'Gus');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    await setCredits(collaborator.userId, 2);
    await setCredits(guest.userId, 5);
    await acceptRole(owner.token, collaborator.token, planId, 'cal-plan-day@example.com', 'Collaborator');
    await acceptRole(owner.token, guest.token, planId, 'gus-plan-day@example.com', 'Guest');
    mockModel(proposedDay());

    const allowed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(collaborator.token))
      .send({ description: DESCRIPTION });
    expect(allowed.status).toBe(200);
    expect(allowed.body.activities).toHaveLength(3);

    const denied = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(guest.token))
      .send({ description: DESCRIPTION });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only Owner or Collaborator can plan a day');
    expect(await getBalance(guest.userId)).toBe(5);

    const deniedInsert = await request(app)
      .post(`/api/plans/${planId}/plan-day/insert`)
      .set(bearer(guest.token))
      .send({
        startTime: '2026-10-28T09:00:00.000Z',
        activities: proposedDay().activities,
      });
    expect(deniedInsert.status).toBe(403);
    expect(deniedInsert.body.message).toBe('Only Owner or Collaborator can plan a day');
    expect(await Event.countDocuments({ planId })).toBe(0);
  });

  test('insert creates accepted activities in order and leaves existing ones', async () => {
    const owner = await registerAndLogin('ada-plan-day-insert@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    const hotel = await addHotel(owner.token, planId);

    const inserted = await request(app)
      .post(`/api/plans/${planId}/plan-day/insert`)
      .set(bearer(owner.token))
      .send({
        startTime: '2026-10-28T10:00:00.000Z',
        activities: [
          {
            type: 'train',
            name: 'Train to Featherdale',
            location: 'Sydney',
            durationMinutes: 45,
          },
          {
            type: 'attraction',
            name: 'Featherdale Wildlife Park',
            location: 'Doonside',
            durationMinutes: 120,
          },
        ],
      });
    expect(inserted.status).toBe(201);
    expect(inserted.body.activities).toHaveLength(2);
    expect(inserted.body.activities[0]._id).not.toBe(hotel._id);
    expect(inserted.body.activities[1]._id).not.toBe(inserted.body.activities[0]._id);
    expect(inserted.body.activities[0].name).toBe('Train to Featherdale');
    expect(inserted.body.activities[0].type).toBe('train');
    expect(inserted.body.activities[0].location).toBe('Sydney');
    expect(inserted.body.activities[0].googlePlaceId || '').toBe('');
    expect(inserted.body.activities[0].durationMinutes).toBe(45);
    expect(inserted.body.activities[1].name).toBe('Featherdale Wildlife Park');
    expect(inserted.body.activities[1].type).toBe('attraction');
    expect(inserted.body.activities[1].location).toBe('Doonside');
    expect(inserted.body.activities[1].durationMinutes).toBe(120);
    expect(new Date(inserted.body.activities[0].startTime).toISOString()).toBe('2026-10-28T10:00:00.000Z');
    expect(new Date(inserted.body.activities[0].endTime).toISOString()).toBe('2026-10-28T10:45:00.000Z');
    expect(new Date(inserted.body.activities[1].startTime).toISOString()).toBe('2026-10-28T10:45:00.000Z');
    expect(new Date(inserted.body.activities[1].endTime).toISOString()).toBe('2026-10-28T12:45:00.000Z');
    expect(inserted.body.activities[0].eventNum).toBeGreaterThan(hotel.eventNum);
    expect(inserted.body.activities[1].eventNum).toBeGreaterThan(inserted.body.activities[0].eventNum);

    const storedHotel = await Event.findById(hotel._id).lean();
    expect(storedHotel.name).toBe('Shangri-La Sydney');
    expect(storedHotel.type).toBe('lodging');
    expect(new Date(storedHotel.startTime).toISOString()).toBe('2026-10-28T08:00:00.000Z');
    expect(new Date(storedHotel.endTime).toISOString()).toBe('2026-10-28T09:00:00.000Z');
    expect(await Event.countDocuments({ planId })).toBe(3);
    expect(axios.post).not.toHaveBeenCalled();

    const itinerary = await request(app)
      .get(`/api/plans/${planId}/itinerary`)
      .set(bearer(owner.token));
    expect(itinerary.status).toBe(200);
    const rows = itinerary.body.events;
    const train = rows.find((row) => row.name === 'Train to Featherdale');
    const park = rows.find((row) => row.name === 'Featherdale Wildlife Park');
    expect(train.type).toBe('train');
    expect(train.location).toBe('Sydney');
    expect(train.durationMinutes).toBe(45);
    expect(park.type).toBe('attraction');
    expect(park.location).toBe('Doonside');
    expect(park.durationMinutes).toBe(120);
  });

  test('insert without a start time begins after the previous activity', async () => {
    const owner = await registerAndLogin('ada-plan-day-chain@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await addHotel(owner.token, planId);

    const inserted = await request(app)
      .post(`/api/plans/${planId}/plan-day/insert`)
      .set(bearer(owner.token))
      .send({
        activities: [
          {
            type: 'walking_or_cycling',
            name: 'Walk to the station',
            location: 'Sydney',
            durationMinutes: 20,
          },
        ],
      });
    expect(inserted.status).toBe(201);
    expect(new Date(inserted.body.activities[0].startTime).toISOString()).toBe('2026-10-28T09:00:00.000Z');
    expect(new Date(inserted.body.activities[0].endTime).toISOString()).toBe('2026-10-28T09:20:00.000Z');
  });

  test('a refinement returns an updated list and charges one credit', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-refine@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 3);
    const hotel = await addHotel(owner.token, planId);
    mockModels([
      proposedDay(),
      refinedDay(),
    ]);

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(proposed.status).toBe(200);
    expect(await getBalance(owner.userId)).toBe(2);

    const missing = await request(app)
      .post(`/api/plans/${planId}/plan-day/refine`)
      .set(bearer(owner.token))
      .send({ activities: proposed.body.activities });
    expect(missing.status).toBe(400);
    expect(missing.body.message).toBe('Instruction is required');

    const refined = await request(app)
      .post(`/api/plans/${planId}/plan-day/refine`)
      .set(bearer(owner.token))
      .send({
        instruction: 'make the park 90 minutes and add lunch after Featherdale, start an hour later',
        activities: proposed.body.activities,
        startTime: proposed.body.defaultStart,
      });
    expect(refined.status).toBe(200);
    expect(refined.body.activities).toEqual(scheduledRefinedDay());
    expect(refined.body.defaultStart).toBe('2026-10-28T10:00:00.000Z');
    expect(await Event.countDocuments({ planId })).toBe(1);
    const stored = await Event.findById(hotel._id).lean();
    expect(stored.name).toBe('Shangri-La Sydney');
    expect(new Date(stored.endTime).toISOString()).toBe('2026-10-28T09:00:00.000Z');
    expect(await getBalance(owner.userId)).toBe(1);
    const calls = xaiCalls();
    expect(calls).toHaveLength(2);
    expect(calls[1][1].model).toBe('grok-4.7');
    expect(calls[1][1].input).toContain('Featherdale Wildlife Park');
    expect(calls[1][1].input).toContain('make the park 90 minutes and add lunch after Featherdale, start an hour later');
    expect(calls[1][1].input).toContain('2026-10-28T09:00:00.000Z');
    expect(calls[1][1].input).toContain('2026-10-28T09:45:00.000Z');
    expect(calls[1][1].text.format.name).toBe('plan_day_refine');

    const inserted = await request(app)
      .post(`/api/plans/${planId}/plan-day/insert`)
      .set(bearer(owner.token))
      .send({
        startTime: refined.body.defaultStart,
        activities: refined.body.activities.slice(0, 2),
      });
    expect(inserted.status).toBe(201);
    expect(inserted.body.activities).toHaveLength(2);
    expect(inserted.body.activities[0].name).toBe('Train to Featherdale');
    expect(inserted.body.activities[1].durationMinutes).toBe(90);
    expect(await getBalance(owner.userId)).toBe(1);
    expect(await Event.countDocuments({ planId })).toBe(3);
  });

  test('a failed refinement does not deduct a credit', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-refine-fail@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    mockModels([
      proposedDay(),
      { activities: [], startTime: '' },
    ]);

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(proposed.status).toBe(200);
    expect(await getBalance(owner.userId)).toBe(1);

    const failed = await request(app)
      .post(`/api/plans/${planId}/plan-day/refine`)
      .set(bearer(owner.token))
      .send({
        instruction: 'make the park 90 minutes',
        activities: proposed.body.activities,
        startTime: proposed.body.defaultStart,
      });
    expect(failed.status).toBe(502);
    expect(failed.body.message).toBe('No usable activities were proposed');
    expect(await getBalance(owner.userId)).toBe(1);
    expect(await Event.countDocuments({ planId })).toBe(0);
    expect(xaiCalls()).toHaveLength(2);
  });

  test('a refinement with no credits returns 402 and skips the model', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-refine-credits@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 1);
    mockModel(proposedDay());

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(proposed.status).toBe(200);
    expect(await getBalance(owner.userId)).toBe(0);
    expect(xaiCalls()).toHaveLength(1);

    const blocked = await request(app)
      .post(`/api/plans/${planId}/plan-day/refine`)
      .set(bearer(owner.token))
      .send({
        instruction: 'make the park 90 minutes',
        activities: proposed.body.activities,
      });
    expect(blocked.status).toBe(402);
    expect(blocked.body).toEqual({ message: 'Insufficient AI credits' });
    expect(xaiCalls()).toHaveLength(1);
    expect(await getBalance(owner.userId)).toBe(0);
    expect(await Event.countDocuments({ planId })).toBe(0);
  });

  test('an unreadable model response returns a specific failure', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-unreadable@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    axios.post.mockImplementation((url) => {
      if (url === XAI_ENDPOINT) {
        return Promise.resolve({ status: 200, data: { output_text: 'not json' } });
      }
      return Promise.resolve({ status: 500, data: {} });
    });

    const failed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(failed.status).toBe(502);
    expect(failed.body.message).toBe('The model response could not be read');
    expect(await getBalance(owner.userId)).toBe(2);
    expect(await Event.countDocuments({ planId })).toBe(0);
  });

  test('a model service error returns the service status', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-status@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    axios.post.mockImplementation((url) => {
      if (url === XAI_ENDPOINT) return Promise.resolve({ status: 503, data: {} });
      return Promise.resolve({ status: 500, data: {} });
    });

    const failed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(failed.status).toBe(502);
    expect(failed.body.message).toBe('The AI service returned status 503');
    expect(await getBalance(owner.userId)).toBe(2);
    expect(await Event.countDocuments({ planId })).toBe(0);
  });

  test('a timeout does not deduct a credit or write activities', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-timeout@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    const timeout = new Error('timeout of 90000ms exceeded');
    timeout.code = 'ECONNABORTED';
    axios.post.mockRejectedValue(timeout);

    const failed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(failed.status).toBe(504);
    expect(failed.body.message).toBe('Plan a day timed out. You can try again or adjust the description.');
    expect(await getBalance(owner.userId)).toBe(2);
    expect(await Event.countDocuments({ planId })).toBe(0);
    expect(xaiCalls()).toHaveLength(1);
  });

  test('a proposal uses the model start and chains later ends from duration', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-times@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    await addHotel(owner.token, planId);
    mockModel({
      activities: [
        {
          type: 'train',
          name: 'Train to Featherdale',
          location: 'Sydney',
          startTime: '2026-10-28T10:00:00.000Z',
          endTime: '2026-10-28T10:45:00.000Z',
        },
        {
          type: 'attraction',
          name: 'Featherdale Wildlife Park',
          location: 'Doonside',
          durationMinutes: 90,
          startTime: '2026-10-28T11:00:00.000Z',
          endTime: '2026-10-28T12:30:00.000Z',
        },
      ],
    });

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: DESCRIPTION });
    expect(proposed.status).toBe(200);
    expect(proposed.body.defaultStart).toBe('2026-10-28T10:00:00.000Z');
    expect(proposed.body.activities).toEqual([
      {
        type: 'train',
        name: 'Train to Featherdale',
        location: 'Sydney',
        durationMinutes: 45,
        startTime: '2026-10-28T10:00:00.000Z',
        endTime: '2026-10-28T10:45:00.000Z',
      },
      {
        type: 'attraction',
        name: 'Featherdale Wildlife Park',
        location: 'Doonside',
        durationMinutes: 90,
        startTime: '2026-10-28T10:45:00.000Z',
        endTime: '2026-10-28T12:15:00.000Z',
      },
    ]);
    expect(await Event.countDocuments({ planId })).toBe(1);

    const inserted = await request(app)
      .post(`/api/plans/${planId}/plan-day/insert`)
      .set(bearer(owner.token))
      .send({
        startTime: proposed.body.defaultStart,
        activities: proposed.body.activities,
      });
    expect(inserted.status).toBe(201);
    expect(new Date(inserted.body.activities[0].startTime).toISOString()).toBe('2026-10-28T10:00:00.000Z');
    expect(new Date(inserted.body.activities[0].endTime).toISOString()).toBe('2026-10-28T10:45:00.000Z');
    expect(new Date(inserted.body.activities[1].startTime).toISOString()).toBe('2026-10-28T10:45:00.000Z');
    expect(new Date(inserted.body.activities[1].endTime).toISOString()).toBe('2026-10-28T12:15:00.000Z');
  });

  test('a guest cannot refine a planned day', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-refine-guest@example.com', 'Ada');
    const guest = await registerAndLogin('gus-plan-day-refine@example.com', 'Gus');
    const planId = await createPlan(owner.token);
    await setCredits(guest.userId, 5);
    await acceptRole(owner.token, guest.token, planId, 'gus-plan-day-refine@example.com', 'Guest');

    const denied = await request(app)
      .post(`/api/plans/${planId}/plan-day/refine`)
      .set(bearer(guest.token))
      .send({
        instruction: 'make the park 90 minutes',
        activities: proposedDay().activities,
      });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only Owner or Collaborator can plan a day');
    expect(axios.post).not.toHaveBeenCalled();
    expect(await getBalance(guest.userId)).toBe(5);
    expect(await Event.countDocuments({ planId })).toBe(0);
  });

  test('named dates start that morning in the plan zone', () => {
    const plan = {
      timeZone: 'Australia/Sydney',
      startDate: '2028-01-10T00:00:00.000Z',
      endDate: '2028-01-20T00:00:00.000Z',
    };
    const morning = '2028-01-15T22:00:00.000Z';
    expect(namedDayStart(
      'A day trip on Sunday 16-Jan-28 via train and bus from Sydney to Featherdale Wildlife Park and then to the Blue Mountain National Park to see the Three Sisters.',
      plan,
      [],
    )).toBe(morning);
    expect(namedDayStart('day trip on 16-Jan-28', plan, [])).toBe(morning);
    expect(namedDayStart('day trip on 16 January 2028', plan, [])).toBe(morning);
    expect(namedDayStart('day trip on the 16th', plan, [])).toBe(morning);
    expect(namedDayStart('day trip on 16 January 2028 at 2pm', plan, [])).toBe('2028-01-16T03:00:00.000Z');
    expect(namedDayStart(DESCRIPTION, plan, [])).toBeNull();
    expect(namedDayStart('day trip on the 16th', {
      timeZone: 'UTC',
      startDate: '2026-10-27T00:00:00.000Z',
      endDate: '2026-11-05T00:00:00.000Z',
    }, [])).toBeNull();
    expect(dayZone({ timeZone: 'UTC', destination: 'Sydney' }, 'day trip from Sydney', [])).toBe('Australia/Sydney');
    expect(namedDayStart(
      'A day trip on Sunday 16-Jan-28 via train and bus from Sydney to Featherdale Wildlife Park.',
      { timeZone: 'UTC', destination: 'Sydney' },
      [],
    )).toBe(morning);
    expect(dayZone({ timeZone: 'UTC', destination: 'Berlin' }, 'day trip in Berlin', [])).toBe('Europe/Berlin');
    expect(dayZone({ timeZone: 'UTC', destination: 'Lisbon' }, 'day trip in Lisbon', [])).toBe('Europe/Lisbon');
    expect(dayZone({ timeZone: 'UTC', destination: 'Auckland' }, 'day trip in Auckland', [])).toBe('Pacific/Auckland');
    expect(dayZone({ timeZone: 'UTC', destination: 'Wellington' }, 'day trip in Wellington', [])).toBe('Pacific/Auckland');
    expect(namedDayStart(
      'day trip on 16 January 2028',
      { timeZone: 'UTC', destination: 'Berlin' },
      [],
    )).toBe('2028-01-16T08:00:00.000Z');
    expect(namedDayStart(
      'day trip on 16 January 2028',
      { timeZone: 'UTC', destination: 'Auckland' },
      [],
    )).toBe('2028-01-15T20:00:00.000Z');
    expect(namedDayStart(
      'day trip on 16 January 2028 at 6am',
      { timeZone: 'UTC', destination: 'Berlin' },
      [],
    )).toBe('2028-01-16T05:00:00.000Z');
  });

  test('an explicit description date starts the proposal that morning, not the previous evening', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-date@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'Australia/Sydney',
      startDate: '2028-01-15T00:00:00.000Z',
      endDate: '2028-01-18T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    const hotel = await request(app)
      .post('/api/activities')
      .set(bearer(owner.token))
      .send({
        planId,
        name: 'Shangri-La Sydney',
        type: 'lodging',
        location: 'Sydney',
        startTime: '2028-01-15T08:00:00.000Z',
        endTime: '2028-01-15T10:00:00.000Z',
      });
    expect(hotel.status).toBe(201);
    mockModel({
      activities: [
        {
          type: 'train',
          name: 'Train to Featherdale',
          location: 'Sydney',
          durationMinutes: 45,
          startTime: '2028-01-15T10:00:00.000Z',
          endTime: '2028-01-15T10:45:00.000Z',
        },
        {
          type: 'attraction',
          name: 'Featherdale Wildlife Park',
          location: 'Doonside',
          durationMinutes: 120,
          startTime: '2028-01-15T10:45:00.000Z',
          endTime: '2028-01-15T12:45:00.000Z',
        },
      ],
    });

    const description = 'A day trip on Sunday 16-Jan-28 via train and bus from Sydney to Featherdale Wildlife Park and then to the Blue Mountain National Park to see the Three Sisters.';
    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description });
    expect(proposed.status).toBe(200);
    expect(proposed.body.defaultStart).toBe('2028-01-15T22:00:00.000Z');
    expect(proposed.body.activities[0].startTime).toBe('2028-01-15T22:00:00.000Z');
    expect(proposed.body.activities[0].endTime).toBe('2028-01-15T22:45:00.000Z');
    expect(proposed.body.activities[1].startTime).toBe('2028-01-15T22:45:00.000Z');
    expect(proposed.body.activities[1].endTime).toBe('2028-01-16T00:45:00.000Z');
    expect(await Event.countDocuments({ planId })).toBe(1);
    expect(await getBalance(owner.userId)).toBe(1);
    const prompt = xaiCalls()[0][1].input;
    expect(prompt).toContain(description);
    expect(prompt).toContain('Extract and use any explicit calendar date in the description.');
    expect(prompt).toContain('Sunday 16-Jan-28, 16-Jan-28, 16 January 2028, and the 16th when the month and year are clear all count as dates.');
    expect(prompt).toContain('as early as 6:00 local time');
    expect(prompt).toContain('around or before 19:00 local time');
    expect(prompt).toContain('After 9:00 and before 17:00 local time is the sweet spot');
    expect(prompt).toContain('Start before 6:00 and return after 19:00, stretching both sides of those bounds');

    const inserted = await request(app)
      .post(`/api/plans/${planId}/plan-day/insert`)
      .set(bearer(owner.token))
      .send({
        startTime: proposed.body.defaultStart,
        activities: proposed.body.activities,
      });
    expect(inserted.status).toBe(201);
    expect(new Date(inserted.body.activities[0].startTime).toISOString()).toBe('2028-01-15T22:00:00.000Z');
    expect(new Date(inserted.body.activities[1].startTime).toISOString()).toBe('2028-01-15T22:45:00.000Z');
    const storedHotel = await Event.findById(hotel.body._id).lean();
    expect(new Date(storedHotel.endTime).toISOString()).toBe('2028-01-15T10:00:00.000Z');
  });

  test('a UTC plan still starts a Sydney day trip on the Sydney calendar day', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-sydney-utc@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'UTC',
      destination: 'Sydney',
      startDate: '2028-01-15T00:00:00.000Z',
      endDate: '2028-01-18T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    mockModel({
      activities: [
        {
          type: 'train',
          name: 'Train to Featherdale',
          location: 'Sydney',
          durationMinutes: 45,
          startTime: '2028-01-15T21:00:00.000Z',
          endTime: '2028-01-15T21:45:00.000Z',
        },
      ],
    });

    const description = 'A day trip on Sunday 16-Jan-28 via train and bus from Sydney to Featherdale Wildlife Park and then to the Blue Mountain National Park to see the Three Sisters.';
    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description });
    expect(proposed.status).toBe(200);
    expect(proposed.body.timeZone).toBe('Australia/Sydney');
    expect(proposed.body.defaultStart).toBe('2028-01-15T22:00:00.000Z');
    expect(proposed.body.activities[0].startTime).toBe('2028-01-15T22:00:00.000Z');
    expect(proposed.body.activities[0].endTime).toBe('2028-01-15T22:45:00.000Z');
    expect(await Event.countDocuments({ planId })).toBe(0);
    const prompt = xaiCalls()[0][1].input;
    expect(prompt).toContain('Day time zone: Australia/Sydney');
    expect(prompt).toContain('Plan time zone: UTC');
    expect(prompt).toContain('Keep the sequence on that calendar day in the day time zone');

    const inserted = await request(app)
      .post(`/api/plans/${planId}/plan-day/insert`)
      .set(bearer(owner.token))
      .send({
        startTime: proposed.body.defaultStart,
        activities: proposed.body.activities,
        timeZone: proposed.body.timeZone,
      });
    expect(inserted.status).toBe(201);
    expect(new Date(inserted.body.activities[0].startTime).toISOString()).toBe('2028-01-15T22:00:00.000Z');
    expect(inserted.body.activities[0].timeZone).toBe('Australia/Sydney');
  });

  test('a UTC plan starts a Berlin day trip on the Berlin calendar day', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-berlin-utc@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'UTC',
      destination: 'Berlin',
      startDate: '2028-01-15T00:00:00.000Z',
      endDate: '2028-01-18T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    mockModel({
      activities: [
        {
          type: 'attraction',
          name: 'Museum Island',
          location: 'Berlin',
          durationMinutes: 90,
          startTime: '2028-01-16T08:00:00.000Z',
          endTime: '2028-01-16T09:30:00.000Z',
        },
      ],
    });

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: 'A day trip in Berlin on 16 January 2028' });
    expect(proposed.status).toBe(200);
    expect(proposed.body.timeZone).toBe('Europe/Berlin');
    expect(proposed.body.defaultStart).toBe('2028-01-16T08:00:00.000Z');
    expect(proposed.body.activities[0].startTime).toBe('2028-01-16T08:00:00.000Z');
    expect(proposed.body.activities[0].endTime).toBe('2028-01-16T09:30:00.000Z');
    const prompt = xaiCalls()[0][1].input;
    expect(prompt).toContain('Day time zone: Europe/Berlin');
    expect(prompt).toContain('Plan time zone: UTC');
    expect(prompt).toContain('as early as 6:00 local time');
    expect(prompt).toContain('around or before 19:00 local time');
    expect(prompt).toContain('After 9:00 and before 17:00 local time is the sweet spot');
    expect(prompt).toContain('Start before 6:00 and return after 19:00, stretching both sides of those bounds');
  });

  test('a short named day stays in the 9:00 to 17:00 local sweet spot', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-sweet-spot@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'UTC',
      destination: 'Lisbon',
      startDate: '2028-01-15T00:00:00.000Z',
      endDate: '2028-01-18T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    mockModel({
      activities: [
        {
          type: 'attraction',
          name: 'Alfama walk',
          location: 'Lisbon',
          durationMinutes: 180,
          startTime: '2028-01-16T07:00:00.000Z',
          endTime: '2028-01-16T10:00:00.000Z',
        },
      ],
    });

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: 'A day trip in Lisbon on 16 January 2028' });
    expect(proposed.status).toBe(200);
    expect(proposed.body.timeZone).toBe('Europe/Lisbon');
    expect(proposed.body.defaultStart).toBe('2028-01-16T09:00:00.000Z');
    expect(proposed.body.activities[0].startTime).toBe('2028-01-16T09:00:00.000Z');
    expect(proposed.body.activities[0].endTime).toBe('2028-01-16T12:00:00.000Z');
  });

  test('a long named day starts earlier than 9:00 so it can return by 19:00 local', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-long-day@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'UTC',
      destination: 'Lisbon',
      startDate: '2028-01-15T00:00:00.000Z',
      endDate: '2028-01-18T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    mockModel({
      activities: [
        {
          type: 'tour',
          name: 'Lisbon day tour',
          location: 'Lisbon',
          durationMinutes: 720,
          startTime: '2028-01-16T09:00:00.000Z',
          endTime: '2028-01-16T21:00:00.000Z',
        },
      ],
    });

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: 'A day trip in Lisbon on 16 January 2028' });
    expect(proposed.status).toBe(200);
    expect(proposed.body.timeZone).toBe('Europe/Lisbon');
    expect(proposed.body.defaultStart).toBe('2028-01-16T07:00:00.000Z');
    expect(proposed.body.activities[0].startTime).toBe('2028-01-16T07:00:00.000Z');
    expect(proposed.body.activities[0].endTime).toBe('2028-01-16T19:00:00.000Z');
    expect(fitNamedDay(
      proposed.body.activities,
      '2028-01-16T09:00:00.000Z',
      'Europe/Lisbon',
      'A day trip in Lisbon on 16 January 2028',
    )[0].startTime).toBe('2028-01-16T07:00:00.000Z');
  });

  test('a named day longer than 6:00 to 19:00 stretches both sides of those bounds', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-stretch@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'UTC',
      destination: 'Lisbon',
      startDate: '2028-01-15T00:00:00.000Z',
      endDate: '2028-01-18T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    mockModel({
      activities: [
        {
          type: 'tour',
          name: 'Packed Lisbon day',
          location: 'Lisbon',
          durationMinutes: 840,
          startTime: '2028-01-16T09:00:00.000Z',
          endTime: '2028-01-16T23:00:00.000Z',
        },
      ],
    });

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: 'A day trip in Lisbon on 16 January 2028 with every major sight' });
    expect(proposed.status).toBe(200);
    expect(proposed.body.timeZone).toBe('Europe/Lisbon');
    expect(proposed.body.defaultStart).toBe('2028-01-16T05:30:00.000Z');
    expect(proposed.body.activities[0].startTime).toBe('2028-01-16T05:30:00.000Z');
    expect(proposed.body.activities[0].endTime).toBe('2028-01-16T19:30:00.000Z');
    expect(fitNamedDay(
      proposed.body.activities,
      '2028-01-16T09:00:00.000Z',
      'Europe/Lisbon',
      'A day trip in Lisbon on 16 January 2028 with every major sight',
    )[0].startTime).toBe('2028-01-16T05:30:00.000Z');
    expect(await Event.countDocuments({ planId })).toBe(0);
  });

  test('a named 6am start stays at 6:00 local', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const owner = await registerAndLogin('ada-plan-day-six-am@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'America/New_York',
      destination: 'Chicago',
      startDate: '2028-07-15T00:00:00.000Z',
      endDate: '2028-07-18T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    mockModel({
      activities: [
        {
          type: 'train',
          name: 'Early train',
          location: 'Chicago',
          durationMinutes: 60,
          startTime: '2028-07-16T12:00:00.000Z',
          endTime: '2028-07-16T13:00:00.000Z',
        },
      ],
    });

    const proposed = await request(app)
      .post(`/api/plans/${planId}/plan-day`)
      .set(bearer(owner.token))
      .send({ description: 'A day trip in Chicago on 16 July 2028 at 6am' });
    expect(proposed.status).toBe(200);
    expect(proposed.body.timeZone).toBe('America/Chicago');
    expect(proposed.body.defaultStart).toBe('2028-07-16T11:00:00.000Z');
    expect(proposed.body.activities[0].startTime).toBe('2028-07-16T11:00:00.000Z');
  });

  test('an unknown place can take its local zone from a maps lookup', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const previousMaps = process.env.GOOGLE_MAPS_API_KEY;
    process.env.GOOGLE_MAPS_API_KEY = 'test-maps-key';
    axios.get.mockImplementation((url) => {
      if (String(url).includes('/geocode/')) {
        return Promise.resolve({
          data: { results: [{ geometry: { location: { lat: -44.67, lng: 167.93 } } }] },
        });
      }
      if (String(url).includes('/timezone/')) {
        return Promise.resolve({ data: { timeZoneId: 'Pacific/Auckland' } });
      }
      return Promise.reject(new Error('unexpected maps url'));
    });
    try {
      const owner = await registerAndLogin('ada-plan-day-maps-zone@example.com', 'Ada');
      const planId = await createPlan(owner.token, {
        timeZone: 'UTC',
        destination: 'Milford Sound',
        startDate: '2028-01-15T00:00:00.000Z',
        endDate: '2028-01-18T00:00:00.000Z',
      });
      await setCredits(owner.userId, 2);
      mockModel({
        activities: [
          {
            type: 'tour',
            name: 'Sound cruise',
            location: 'Milford Sound',
            durationMinutes: 120,
            startTime: '2028-01-16T08:00:00.000Z',
            endTime: '2028-01-16T10:00:00.000Z',
          },
        ],
      });

      const proposed = await request(app)
        .post(`/api/plans/${planId}/plan-day`)
        .set(bearer(owner.token))
        .send({ description: 'A day trip on 16 January 2028' });
      expect(proposed.status).toBe(200);
      expect(proposed.body.timeZone).toBe('Pacific/Auckland');
      expect(proposed.body.defaultStart).toBe('2028-01-15T20:00:00.000Z');
      expect(axios.get).toHaveBeenCalled();
    } finally {
      if (previousMaps == null) delete process.env.GOOGLE_MAPS_API_KEY;
      else process.env.GOOGLE_MAPS_API_KEY = previousMaps;
    }
  });

  test('a proposal can flag closed hours and a sharp transit time without writing', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const previousMaps = process.env.GOOGLE_MAPS_API_KEY;
    process.env.GOOGLE_MAPS_API_KEY = 'test-maps-key';
    const owner = await registerAndLogin('ada-plan-day-hours@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'UTC',
      destination: 'Sydney',
      startDate: '2026-10-27T00:00:00.000Z',
      endDate: '2026-10-30T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    axios.post.mockImplementation((url) => {
      if (url === XAI_ENDPOINT) {
        return Promise.resolve(modelPayload({
          activities: [
            {
              type: 'train',
              name: 'Train to Featherdale',
              location: 'Sydney',
              durationMinutes: 30,
              startTime: '2026-10-28T08:00:00.000Z',
              endTime: '2026-10-28T08:30:00.000Z',
            },
            {
              type: 'attraction',
              name: 'Featherdale Wildlife Park',
              location: 'Doonside',
              durationMinutes: 90,
              startTime: '2026-10-28T08:30:00.000Z',
              endTime: '2026-10-28T10:00:00.000Z',
            },
          ],
        }));
      }
      if (String(url).includes('places:searchText')) {
        return Promise.resolve({
          status: 200,
          data: {
            places: [{
              displayName: { text: 'Featherdale Wildlife Park' },
              regularOpeningHours: {
                periods: [{
                  open: { day: 3, hour: 10, minute: 0 },
                  close: { day: 3, hour: 17, minute: 0 },
                }],
              },
            }],
          },
        });
      }
      if (String(url).includes('computeRoutes')) {
        return Promise.resolve({
          status: 200,
          data: { routes: [{ duration: '3300s' }] },
        });
      }
      return Promise.resolve({ status: 500, data: {} });
    });

    try {
      const proposed = await request(app)
        .post(`/api/plans/${planId}/plan-day`)
        .set(bearer(owner.token))
        .send({ description: 'Train to Featherdale on 28 October 2026 at 8am' });
      expect(proposed.status).toBe(200);
      expect(proposed.body.activities[0].durationMinutes).toBe(30);
      expect(proposed.body.activities[0].transitNote).toBe('Proposed 30m, Maps ~55m');
      expect(proposed.body.activities[1].hoursNote).toBe('Opens at 10:00');
      expect(proposed.body.activities[1].durationMinutes).toBe(90);
      expect(proposed.body.defaultStart).toBe(proposed.body.activities[0].startTime);
      expect(await Event.countDocuments({ planId })).toBe(0);
      expect(await getBalance(owner.userId)).toBe(1);

      const inserted = await request(app)
        .post(`/api/plans/${planId}/plan-day/insert`)
        .set(bearer(owner.token))
        .send({
          startTime: proposed.body.defaultStart,
          activities: proposed.body.activities,
        });
      expect(inserted.status).toBe(201);
      expect(inserted.body.activities).toHaveLength(2);
      expect(inserted.body.activities[0].durationMinutes || inserted.body.activities[0].duration).toBe(30);
      expect(await getBalance(owner.userId)).toBe(1);
    } finally {
      if (previousMaps == null) delete process.env.GOOGLE_MAPS_API_KEY;
      else process.env.GOOGLE_MAPS_API_KEY = previousMaps;
    }
  });

  test('a proposal can show a Maps transit departure without writing', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const previousMaps = process.env.GOOGLE_MAPS_API_KEY;
    process.env.GOOGLE_MAPS_API_KEY = 'test-maps-key';
    const owner = await registerAndLogin('ada-plan-day-departure@example.com', 'Ada');
    const planId = await createPlan(owner.token, {
      timeZone: 'UTC',
      destination: 'Sydney',
      startDate: '2026-10-27T00:00:00.000Z',
      endDate: '2026-10-30T00:00:00.000Z',
    });
    await setCredits(owner.userId, 2);
    const routeBodies = [];
    axios.post.mockImplementation((url, body) => {
      if (url === XAI_ENDPOINT) {
        return Promise.resolve(modelPayload({
          activities: [
            {
              type: 'train',
              name: 'Train to Featherdale',
              location: 'Sydney',
              durationMinutes: 30,
              startTime: '2026-10-28T08:00:00.000Z',
              endTime: '2026-10-28T08:30:00.000Z',
            },
            {
              type: 'attraction',
              name: 'Featherdale Wildlife Park',
              location: 'Doonside',
              durationMinutes: 90,
              startTime: '2026-10-28T08:30:00.000Z',
              endTime: '2026-10-28T10:00:00.000Z',
            },
          ],
        }));
      }
      if (String(url).includes('places:searchText')) {
        return Promise.resolve({
          status: 200,
          data: {
            places: [{
              displayName: { text: 'Featherdale Wildlife Park' },
              regularOpeningHours: {
                periods: [{
                  open: { day: 3, hour: 10, minute: 0 },
                  close: { day: 3, hour: 17, minute: 0 },
                }],
              },
            }],
          },
        });
      }
      if (String(url).includes('computeRoutes')) {
        routeBodies.push(body);
        return Promise.resolve({
          status: 200,
          data: {
            routes: [{
              duration: '3300s',
              legs: [{
                steps: [{
                  transitDetails: {
                    stopDetails: {
                      departureTime: '2026-10-27T21:12:00.000Z',
                      arrivalTime: '2026-10-27T22:07:00.000Z',
                    },
                  },
                }],
              }],
            }],
          },
        });
      }
      return Promise.resolve({ status: 500, data: {} });
    });

    try {
      const proposed = await request(app)
        .post(`/api/plans/${planId}/plan-day`)
        .set(bearer(owner.token))
        .send({ description: 'Train to Featherdale on 28 October 2026 at 8am' });
      expect(proposed.status).toBe(200);
      expect(routeBodies[0].travelMode).toBe('TRANSIT');
      expect(routeBodies[0].departureTime).toBe(proposed.body.activities[0].startTime);
      expect(proposed.body.activities[0].transitNote)
        .toBe('Departs 8:12, arrives 9:07. Proposed 30m, Maps ~55m');
      expect(proposed.body.activities[0].startTime).toBe(proposed.body.defaultStart);
      expect(proposed.body.activities[0].durationMinutes).toBe(30);
      expect(proposed.body.activities[1].hoursNote).toBe('Opens at 10:00');
      expect(await Event.countDocuments({ planId })).toBe(0);
      expect(await getBalance(owner.userId)).toBe(1);

      const inserted = await request(app)
        .post(`/api/plans/${planId}/plan-day/insert`)
        .set(bearer(owner.token))
        .send({
          startTime: proposed.body.defaultStart,
          activities: proposed.body.activities,
        });
      expect(inserted.status).toBe(201);
      expect(inserted.body.activities).toHaveLength(2);
      expect(await getBalance(owner.userId)).toBe(1);
    } finally {
      if (previousMaps == null) delete process.env.GOOGLE_MAPS_API_KEY;
      else process.env.GOOGLE_MAPS_API_KEY = previousMaps;
    }
  });

  test('a places lookup failure still returns the proposal', async () => {
    process.env.XAI_API_KEY = SERVER_KEY;
    const previousMaps = process.env.GOOGLE_MAPS_API_KEY;
    process.env.GOOGLE_MAPS_API_KEY = 'test-maps-key';
    const owner = await registerAndLogin('ada-plan-day-hours-fail@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    mockModel(proposedDay());

    try {
      const proposed = await request(app)
        .post(`/api/plans/${planId}/plan-day`)
        .set(bearer(owner.token))
        .send({ description: DESCRIPTION });
      expect(proposed.status).toBe(200);
      expect(proposed.body.activities).toEqual(scheduledProposedDay());
      expect(proposed.body.activities[1].hoursNote).toBeUndefined();
    } finally {
      if (previousMaps == null) delete process.env.GOOGLE_MAPS_API_KEY;
      else process.env.GOOGLE_MAPS_API_KEY = previousMaps;
    }
  });
});
