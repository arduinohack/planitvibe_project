jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const User = require('../models/User');

jest.setTimeout(30000);

let mongo;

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
  return {
    token: loginRes.body.token,
    userId: loginRes.body.user._id,
    user: loginRes.body.user,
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

describe('preferred boat navigation', () => {
  test('defaults to C-MAP and round-trips the saved choice', async () => {
    const ada = await registerAndLogin('ada-boat@example.com');
    expect(ada.user.boatNavigation).toBe('cmap');

    const bad = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ boatNavigation: 'waze' });
    expect(bad.status).toBe(400);

    const saved = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ boatNavigation: ' Navionics ' });
    expect(saved.status).toBe(200);
    expect(saved.body.user.boatNavigation).toBe('navionics');

    const again = await request(app)
      .post('/api/auth/login')
      .send({ email: 'ada-boat@example.com', password: 'password1' });
    expect(again.status).toBe(200);
    expect(again.body.user.boatNavigation).toBe('navionics');

    const google = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${again.body.token}`)
      .send({ boatNavigation: 'google_maps' });
    expect(google.status).toBe(200);
    expect(google.body.user.boatNavigation).toBe('google_maps');

    const named = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${again.body.token}`)
      .send({ firstName: 'Augusta' });
    expect(named.status).toBe(200);
    expect(named.body.user.boatNavigation).toBe('google_maps');
    expect(named.body.user.firstName).toBe('Augusta');
  });
});
