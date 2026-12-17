jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const User = require('../models/User');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');

jest.setTimeout(30000);

const TERMS_MESSAGE = 'You must accept the Terms and Privacy Policy';
const TERMS_VERSION = 'beta-2026-12-16';

let mongo;

function registerFields(email, extra = {}) {
  return {
    firstName: 'Ada',
    lastName: 'Lovelace',
    email,
    password: 'password1',
    ...extra,
  };
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

afterEach(async () => {
  await User.deleteMany({});
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('terms acceptance on register', () => {
  test('registration fails without the acceptance flag', async () => {
    const email = 'ada-terms-missing@example.com';
    await allowRegister(email);
    const missing = await request(app)
      .post('/api/auth/register')
      .send(registerFields(email));
    await clearRegisterInvite(email);
    expect(missing.status).toBe(400);
    expect(missing.body.message).toBe(TERMS_MESSAGE);
    expect(await User.countDocuments({ email })).toBe(0);

    await allowRegister(email);
    const declined = await request(app)
      .post('/api/auth/register')
      .send(registerFields(email, { termsAccepted: false }));
    await clearRegisterInvite(email);
    expect(declined.status).toBe(400);
    expect(declined.body.message).toBe(TERMS_MESSAGE);
    expect(await User.countDocuments({ email })).toBe(0);
  });

  test('registration stores the acceptance date and version', async () => {
    const email = 'ada-terms-yes@example.com';
    const before = Date.now();
    await allowRegister(email);
    const registered = await request(app)
      .post('/api/auth/register')
      .send(registerFields(email, { termsAccepted: true }));
    await clearRegisterInvite(email);
    expect(registered.status).toBe(201);

    const user = await User.findOne({ email });
    expect(user.termsVersion).toBe(TERMS_VERSION);
    expect(user.termsAcceptedAt).toBeInstanceOf(Date);
    expect(user.termsAcceptedAt.getTime()).toBeGreaterThanOrEqual(before - 1000);
    expect(user.termsAcceptedAt.getTime()).toBeLessThanOrEqual(Date.now() + 1000);
  });
});
