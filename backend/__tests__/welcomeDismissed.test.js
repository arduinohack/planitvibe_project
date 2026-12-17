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

describe('welcome dialog flag', () => {
  test('starts false, can be set true, and stays on the profile', async () => {
    const ada = await registerAndLogin('ada-welcome@example.com');
    expect(ada.user.welcomeDismissed).toBe(false);

    const profile = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(profile.status).toBe(200);
    expect(profile.body.welcomeDismissed).toBe(false);

    const saved = await request(app)
      .patch(`/api/auth/users/${ada.userId}`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ welcomeDismissed: true });
    expect(saved.status).toBe(200);
    expect(saved.body.user.welcomeDismissed).toBe(true);

    const again = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(again.status).toBe(200);
    expect(again.body.welcomeDismissed).toBe(true);

    const relogin = await request(app)
      .post('/api/auth/login')
      .send({ email: 'ada-welcome@example.com', password: 'password1' });
    expect(relogin.status).toBe(200);
    expect(relogin.body.user.welcomeDismissed).toBe(true);
  });

  test('a user saved before the flag still reads false', async () => {
    const ada = await registerAndLogin('ada-old-welcome@example.com');
    await User.updateOne({ _id: ada.userId }, { $unset: { welcomeDismissed: 1 } });

    const profile = await request(app)
      .get('/api/users/me')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(profile.status).toBe(200);
    expect(profile.body.welcomeDismissed).toBe(false);

    const relogin = await request(app)
      .post('/api/auth/login')
      .send({ email: 'ada-old-welcome@example.com', password: 'password1' });
    expect(relogin.status).toBe(200);
    expect(relogin.body.user.welcomeDismissed).toBe(false);
  });
});
