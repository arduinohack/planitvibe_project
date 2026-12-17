jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const Airport = require('../models/Airport');
const AirportImport = require('../models/AirportImport');
const User = require('../models/User');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const {
  importIsDue,
  recordAirportImport,
  runScheduledAirportImport,
  WEEK_MS,
} = require('../utils/airportImport');

jest.setTimeout(30000);

let mongo;

const ATL = { code: 'ATL', name: 'Hartsfield-Jackson Atlanta', city: 'Atlanta' };

async function registerAndLogin(email) {
  await allowRegister(email);
  const registerRes = await request(app)
    .post('/api/auth/register')
    .send({ firstName: 'Ada', lastName: 'Lovelace', email, password: 'password1', termsAccepted: true });
  await clearRegisterInvite(email);
  expect(registerRes.status).toBe(201);
  const loginRes = await request(app)
    .post('/api/auth/login')
    .send({ email, password: 'password1' });
  expect(loginRes.status).toBe(200);
  return { token: loginRes.body.token, userId: loginRes.body.user._id };
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

afterEach(async () => {
  await Promise.all([
    Airport.deleteMany({}),
    AirportImport.deleteMany({}),
    User.deleteMany({}),
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('airport import schedule', () => {
  test('a success is logged and a fresh list waits a week', async () => {
    const now = new Date('2026-12-11T12:00:00.000Z');
    expect(importIsDue(null, now)).toBe(true);
    expect(importIsDue(new Date(now.getTime() - WEEK_MS + 1000), now)).toBe(false);
    expect(importIsDue(new Date(now.getTime() - WEEK_MS), now)).toBe(true);

    const first = await runScheduledAirportImport(async () => [ATL]);
    expect(first.ran).toBe(true);
    expect(first.inserted).toBe(1);
    const stored = await Airport.findOne({ code: 'ATL' }).lean();
    expect(stored.name).toBe(ATL.name);
    const logged = await AirportImport.find({}).lean();
    expect(logged).toHaveLength(1);
    expect(logged[0].status).toBe('ok');
    expect(logged[0].source).toBe('schedule');
    expect(logged[0].inserted).toBe(1);
    expect(logged[0].finishedAt).toBeInstanceOf(Date);

    let calls = 0;
    const again = await runScheduledAirportImport(async () => {
      calls += 1;
      return [ATL];
    });
    expect(again).toEqual(expect.objectContaining({ ran: false, reason: 'fresh' }));
    expect(calls).toBe(0);
    expect(await AirportImport.countDocuments({})).toBe(1);
  });

  test('a failed import is logged and stays due', async () => {
    const failed = await runScheduledAirportImport(async () => {
      throw new Error('source down');
    });
    expect(failed.error).toBe(true);
    const row = await AirportImport.findOne({}).lean();
    expect(row.status).toBe('error');
    expect(row.source).toBe('schedule');
    expect(row.message).toBe('source down');
    expect(await Airport.countDocuments({})).toBe(0);

    const empty = await recordAirportImport({
      source: 'script',
      loadRows: async () => [],
    }).catch((err) => err);
    expect(empty).toBeInstanceOf(Error);
    expect(empty.message).toBe('Airport source had no rows');

    const retry = await runScheduledAirportImport(async () => [ATL]);
    expect(retry.ran).toBe(true);
    expect(retry.inserted).toBe(1);
    const rows = await AirportImport.find({}).lean();
    expect(rows.filter((item) => item.status === 'error')).toHaveLength(2);
    expect(rows.filter((item) => item.source === 'script')).toHaveLength(1);
    expect(rows.filter((item) => item.status === 'ok')).toHaveLength(1);
  });
});

describe('GET /api/admin/airport-imports', () => {
  test('an admin sees the logged runs and other callers do not', async () => {
    await recordAirportImport({
      source: 'script',
      loadRows: async () => [ATL],
    });
    const ada = await registerAndLogin('ada-airport-admin@example.com');
    const sam = await registerAndLogin('sam-airport-admin@example.com');
    await User.updateOne({ _id: ada.userId }, { $set: { role: 'admin' } });

    const missing = await request(app).get('/api/admin/airport-imports');
    expect(missing.status).toBe(401);

    const member = await request(app)
      .get('/api/admin/airport-imports')
      .set('Authorization', `Bearer ${sam.token}`);
    expect(member.status).toBe(403);
    expect(member.body.message).toBe('Admin access required');

    const listed = await request(app)
      .get('/api/admin/airport-imports')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(listed.status).toBe(200);
    expect(listed.body.imports).toHaveLength(1);
    expect(listed.body.imports[0]).toEqual(expect.objectContaining({
      status: 'ok',
      source: 'script',
      inserted: 1,
      updated: 0,
      skipped: 0,
      message: '',
    }));
    expect(listed.body.lastSuccessAt).toBeTruthy();
    expect(new Date(listed.body.nextDueAt).getTime())
      .toBe(new Date(listed.body.lastSuccessAt).getTime() + WEEK_MS);
  });
});
