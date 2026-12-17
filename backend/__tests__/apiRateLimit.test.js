const previousRateLimit = process.env.API_RATE_LIMIT;
process.env.API_RATE_LIMIT = '1';

const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const User = require('../models/User');
const Invitation = require('../models/Invitation');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const {
  resetApiRateLimits,
  shutdownApiRateLimits,
  TOO_MANY_REQUESTS,
} = require('../middleware/rateLimit');

jest.setTimeout(120000);

let mongo;
let hits;
const previousRedis = global.redisClient;

function installRedis() {
  hits = new Map();
  const scripts = new Map();
  const commands = [];
  let shaCount = 0;
  global.redisClient = {
    async get() {
      return null;
    },
    async set() {
      return 'OK';
    },
    async sAdd() {
      return 1;
    },
    async expire() {
      return 1;
    },
    async sendCommand(args) {
      const name = String(args[0]).toUpperCase();
      commands.push(name);
      if (name === 'SCRIPT' && String(args[1]).toUpperCase() === 'LOAD') {
        const sha = `sha-${shaCount}`;
        shaCount += 1;
        scripts.set(sha, args[2]);
        return sha;
      }
      if (name === 'EVALSHA') {
        const sha = args[1];
        if (!scripts.has(sha)) throw new Error('NOSCRIPT No matching script');
        const key = args[3];
        const windowMs = Number(args[4]);
        const now = Date.now();
        let row = hits.get(key);
        if (!row || row.expiresAt <= now) {
          row = { count: 1, expiresAt: now + windowMs };
          hits.set(key, row);
          return [1, windowMs];
        }
        row.count += 1;
        return [row.count, row.expiresAt - now];
      }
      if (name === 'DECR') {
        const row = hits.get(args[1]);
        if (row && row.count > 0) row.count -= 1;
        return row ? row.count : 0;
      }
      if (name === 'DEL') {
        hits.delete(args[1]);
        return 1;
      }
      throw new Error(`unexpected redis command ${name}`);
    },
  };
  return commands;
}

const commands = installRedis();

function client(ip) {
  const req = request(app);
  return {
    post(path) {
      const call = req.post(path);
      if (ip) call.set('X-Forwarded-For', ip);
      return call;
    },
    get(path) {
      const call = req.get(path);
      if (ip) call.set('X-Forwarded-For', ip);
      return call;
    },
  };
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

beforeEach(async () => {
  process.env.API_RATE_LIMIT = '1';
  hits.clear();
  await resetApiRateLimits();
  await Promise.all([
    User.deleteMany({}),
    Invitation.deleteMany({}),
  ]);
});

afterAll(async () => {
  if (previousRateLimit == null) delete process.env.API_RATE_LIMIT;
  else process.env.API_RATE_LIMIT = previousRateLimit;
  if (previousRedis === undefined) delete global.redisClient;
  else global.redisClient = previousRedis;
  shutdownApiRateLimits();
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('API rate limits', () => {
  test('an IP can make 30 unauthenticated requests and is blocked on 31', async () => {
    const ip = '198.51.100.10';
    for (let i = 0; i < 30; i += 1) {
      const res = await client(ip).get('/');
      expect(res.status).toBe(200);
    }
    const blocked = await client(ip).get('/');
    expect(blocked.status).toBe(429);
    expect(blocked.body).toEqual(TOO_MANY_REQUESTS);
    expect(hits.get('rl:ip:198.51.100.10').count).toBe(31);
    expect(commands).toContain('EVALSHA');
  });

  test('a user can make 120 requests in the window and is blocked on 121', async () => {
    const email = 'rate-limit-user@example.com';
    await allowRegister(email);
    const registerRes = await client('198.51.100.20')
      .post('/api/auth/register')
      .send({
        firstName: 'Ada',
        lastName: 'Lovelace',
        email,
        password: 'password1',
        termsAccepted: true
      });
    await clearRegisterInvite(email);
    expect(registerRes.status).toBe(201);

    const loginRes = await client('198.51.100.20')
      .post('/api/auth/login')
      .send({ email, password: 'password1' });
    expect(loginRes.status).toBe(200);
    const token = loginRes.body.token;
    expect(typeof token).toBe('string');

    for (let i = 0; i < 120; i += 1) {
      const res = await client('198.51.100.21')
        .get('/api/protected')
        .set('Authorization', `Bearer ${token}`);
      expect(res.status).toBe(200);
    }

    const blocked = await client('198.51.100.21')
      .get('/api/protected')
      .set('Authorization', `Bearer ${token}`);
    expect(blocked.status).toBe(429);
    expect(blocked.body).toEqual(TOO_MANY_REQUESTS);
    expect(hits.has('rl:ip:198.51.100.21')).toBe(false);

    const userHits = [...hits.keys()].filter((key) => key.startsWith('rl:user:'));
    expect(userHits).toHaveLength(1);
    expect(hits.get(userHits[0]).count).toBe(121);
  });

  test('a 429 response contains the expected message', async () => {
    const ip = '198.51.100.30';
    for (let i = 0; i < 30; i += 1) {
      await client(ip).get('/');
    }
    const blocked = await client(ip).get('/');
    expect(blocked.status).toBe(429);
    expect(blocked.body).toEqual({
      error: 'Too many requests. Please try again later.',
    });
  });
});
