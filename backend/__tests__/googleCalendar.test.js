jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

jest.mock('axios', () => ({
  post: jest.fn(),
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
const {
  FREEBUSY_SCOPE,
  TOKEN_URL,
  REVOKE_URL,
  FREEBUSY_URL,
  saveRefreshToken,
  calendarConnected,
} = require('../utils/googleCalendar');

jest.setTimeout(30000);

const SECRET = '0123456789abcdef0123456789abcdef';
const CLIENT_ID = 'calendar-client-id';
const CLIENT_SECRET = 'calendar-client-secret';
const REDIRECT = 'https://staging.planitvibe.com/api/google-calendar/callback';
const REFRESH = 'refresh-token-ada-do-not-echo';
const ACCESS = 'access-token-ada';

let mongo;
const previousSecret = process.env.AI_KEY_ENCRYPTION_SECRET;
const previousClientId = process.env.GOOGLE_CALENDAR_CLIENT_ID;
const previousClientSecret = process.env.GOOGLE_CALENDAR_CLIENT_SECRET;
const previousRedirect = process.env.GOOGLE_CALENDAR_REDIRECT_URI;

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
    email,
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
      startDate: '2026-08-01T00:00:00.000Z',
      endDate: '2026-08-10T00:00:00.000Z',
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
  const accept = await request(app)
    .post(`/api/invites/invitations/${invite.body.invitation._id}/respond`)
    .set('Authorization', `Bearer ${memberToken}`)
    .send({ status: 'accepted' });
  expect(accept.status).toBe(200);
}

function formBody(data) {
  if (typeof data === 'string') return new URLSearchParams(data);
  if (data && typeof data === 'object') return data;
  return new URLSearchParams();
}

function field(data, name) {
  const body = formBody(data);
  if (typeof body.get === 'function') return body.get(name);
  return body[name];
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

beforeEach(() => {
  process.env.AI_KEY_ENCRYPTION_SECRET = SECRET;
  process.env.GOOGLE_CALENDAR_CLIENT_ID = CLIENT_ID;
  process.env.GOOGLE_CALENDAR_CLIENT_SECRET = CLIENT_SECRET;
  process.env.GOOGLE_CALENDAR_REDIRECT_URI = REDIRECT;
  axios.post.mockReset();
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
  if (previousSecret == null) delete process.env.AI_KEY_ENCRYPTION_SECRET;
  else process.env.AI_KEY_ENCRYPTION_SECRET = previousSecret;
  if (previousClientId == null) delete process.env.GOOGLE_CALENDAR_CLIENT_ID;
  else process.env.GOOGLE_CALENDAR_CLIENT_ID = previousClientId;
  if (previousClientSecret == null) delete process.env.GOOGLE_CALENDAR_CLIENT_SECRET;
  else process.env.GOOGLE_CALENDAR_CLIENT_SECRET = previousClientSecret;
  if (previousRedirect == null) delete process.env.GOOGLE_CALENDAR_REDIRECT_URI;
  else process.env.GOOGLE_CALENDAR_REDIRECT_URI = previousRedirect;
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('Google Calendar connect', () => {
  test('connect URL asks for free/busy only and callback stores an encrypted refresh token', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-cal@example.com',
    });

    const started = await request(app)
      .post('/api/users/me/google-calendar/connect')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(started.status).toBe(200);
    expect(started.body.url).toEqual(expect.any(String));
    const authUrl = new URL(started.body.url);
    expect(authUrl.origin + authUrl.pathname).toBe('https://accounts.google.com/o/oauth2/v2/auth');
    expect(authUrl.searchParams.get('scope')).toBe(FREEBUSY_SCOPE);
    expect(authUrl.searchParams.get('scope')).not.toContain('calendar.readonly');
    expect(authUrl.searchParams.get('access_type')).toBe('offline');
    expect(authUrl.searchParams.get('include_granted_scopes')).toBe('false');
    const state = authUrl.searchParams.get('state');
    expect(state).toEqual(expect.any(String));

    axios.post.mockImplementation(async (url) => {
      if (url === TOKEN_URL) {
        return {
          status: 200,
          data: {
            access_token: ACCESS,
            refresh_token: REFRESH,
            scope: FREEBUSY_SCOPE,
          },
        };
      }
      throw new Error(`unexpected axios url ${url}`);
    });

    const callback = await request(app)
      .get('/api/google-calendar/callback')
      .query({ code: 'auth-code', state });
    expect(callback.status).toBe(200);
    expect(callback.text).toContain('Google Calendar connected');
    expect(callback.text).toContain('We only see busy times, not what you are doing.');
    expect(callback.text).not.toContain(REFRESH);

    const status = await request(app)
      .get('/api/users/me/google-calendar')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(status.status).toBe(200);
    expect(status.body).toEqual({ connected: true });

    const stored = await User.findById(ada.userId)
      .select('+googleCalendarRefreshTokenEncrypted')
      .lean();
    expect(stored.googleCalendarRefreshTokenEncrypted).toEqual(expect.any(String));
    expect(stored.googleCalendarRefreshTokenEncrypted).not.toBe(REFRESH);
    expect(stored.googleCalendarRefreshTokenEncrypted).not.toContain(REFRESH);

    const login = await request(app)
      .post('/api/auth/login')
      .send({ email: ada.email, password: 'password1' });
    expect(login.status).toBe(200);
    expect(login.body.user.googleCalendarRefreshTokenEncrypted).toBeUndefined();
    expect(JSON.stringify(login.body)).not.toContain(REFRESH);
  });

  test('disconnect deletes the stored token', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-cal-off@example.com',
    });
    await saveRefreshToken(ada.userId, REFRESH);
    axios.post.mockResolvedValue({ status: 200, data: {} });

    const disconnected = await request(app)
      .delete('/api/users/me/google-calendar')
      .set('Authorization', `Bearer ${ada.token}`);
    expect(disconnected.status).toBe(200);
    expect(disconnected.body).toEqual({ connected: false });
    expect(await calendarConnected(ada.userId)).toBe(false);
    const stored = await User.findById(ada.userId)
      .select('+googleCalendarRefreshTokenEncrypted')
      .lean();
    expect(stored.googleCalendarRefreshTokenEncrypted).toBeUndefined();
    expect(axios.post.mock.calls.some((call) => call[0] === REVOKE_URL)).toBe(true);
  });

  test('callback rejects a grant that is not free/busy only', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-cal-scope@example.com',
    });
    const started = await request(app)
      .post('/api/users/me/google-calendar/connect')
      .set('Authorization', `Bearer ${ada.token}`);
    const state = new URL(started.body.url).searchParams.get('state');
    axios.post.mockResolvedValue({
      status: 200,
      data: {
        refresh_token: REFRESH,
        scope: 'https://www.googleapis.com/auth/calendar.readonly',
      },
    });
    const callback = await request(app)
      .get('/api/google-calendar/callback')
      .query({ code: 'auth-code', state });
    expect(callback.status).toBe(400);
    expect(await calendarConnected(ada.userId)).toBe(false);
  });
});

describe('POST /api/plans/:planId/free-busy', () => {
  test('Guest and non-member cannot query, Owner and Collaborator can', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-fb@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-fb@example.com',
    });
    const alan = await registerAndLogin({
      firstName: 'Alan',
      lastName: 'Turing',
      email: 'alan-fb@example.com',
    });
    const eve = await registerAndLogin({
      firstName: 'Eve',
      lastName: 'Example',
      email: 'eve-fb@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, grace.token, planId, grace.email, 'Collaborator');
    await acceptRole(ada.token, alan.token, planId, alan.email, 'Guest');

    const body = { startDate: '2026-08-01', endDate: '2026-08-02' };
    const guest = await request(app)
      .post(`/api/plans/${planId}/free-busy`)
      .set('Authorization', `Bearer ${alan.token}`)
      .send(body);
    expect(guest.status).toBe(403);

    const outsider = await request(app)
      .post(`/api/plans/${planId}/free-busy`)
      .set('Authorization', `Bearer ${eve.token}`)
      .send(body);
    expect(outsider.status).toBe(403);

    const owner = await request(app)
      .post(`/api/plans/${planId}/free-busy`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send(body);
    expect(owner.status).toBe(200);

    const collaborator = await request(app)
      .post(`/api/plans/${planId}/free-busy`)
      .set('Authorization', `Bearer ${grace.token}`)
      .send(body);
    expect(collaborator.status).toBe(200);
  });

  test('returns day summary with busy start/end only and does not change the plan start', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-fb-sum@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-fb-sum@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, grace.token, planId, grace.email, 'Collaborator');
    await saveRefreshToken(ada.userId, 'refresh-ada');
    await saveRefreshToken(grace.userId, 'refresh-grace');

    axios.post.mockImplementation(async (url, data, config) => {
      if (url === TOKEN_URL) {
        const refresh = field(data, 'refresh_token');
        return {
          status: 200,
          data: { access_token: refresh === 'refresh-ada' ? 'access-ada' : 'access-grace' },
        };
      }
      if (url === FREEBUSY_URL) {
        const auth = config && config.headers && config.headers.Authorization;
        if (auth === 'Bearer access-ada') {
          return {
            status: 200,
            data: {
              calendars: {
                primary: {
                  busy: [{
                    start: '2026-08-01T10:00:00.000Z',
                    end: '2026-08-01T11:00:00.000Z',
                    title: 'Secret meeting',
                    summary: 'Secret meeting',
                    description: 'Do not leak',
                  }],
                },
              },
            },
          };
        }
        return { status: 200, data: { calendars: { primary: { busy: [] } } } };
      }
      throw new Error(`unexpected axios url ${url}`);
    });

    const before = await Plan.findById(planId).lean();
    const res = await request(app)
      .post(`/api/plans/${planId}/free-busy`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        startDate: '2026-08-01',
        endDate: '2026-08-02',
        windowStart: '09:00',
        windowEnd: '17:00',
      });
    expect(res.status).toBe(200);
    expect(res.body.days).toHaveLength(2);
    const day = res.body.days[0];
    expect(day.date).toBe('2026-08-01');
    expect(day.busy.map((row) => row.name)).toEqual(['Ada Lovelace']);
    expect(day.free.map((row) => row.name)).toEqual(['Grace Hopper']);
    expect(day.busy[0].blocks).toEqual([{
      start: '2026-08-01T10:00:00.000Z',
      end: '2026-08-01T11:00:00.000Z',
    }]);
    expect(Object.keys(day.busy[0].blocks[0]).sort()).toEqual(['end', 'start']);
    const payload = JSON.stringify(res.body);
    expect(payload).not.toContain('Secret meeting');
    expect(payload).not.toContain('Do not leak');
    expect(payload).not.toContain('title');
    expect(payload).not.toContain('description');
    expect(axios.post.mock.calls.every((call) => call[0] !== 'https://www.googleapis.com/calendar/v3/calendars/primary/events')).toBe(true);

    const after = await Plan.findById(planId).lean();
    expect(new Date(after.startDate).toISOString()).toBe(new Date(before.startDate).toISOString());
  });

  test('expired token marks that user not connected and still returns the others', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-fb-exp@example.com',
    });
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace-fb-exp@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, grace.token, planId, grace.email, 'Collaborator');
    await saveRefreshToken(ada.userId, 'refresh-ada');
    await saveRefreshToken(grace.userId, 'refresh-grace-revoked');

    axios.post.mockImplementation(async (url, data) => {
      if (url === TOKEN_URL) {
        const refresh = field(data, 'refresh_token');
        if (refresh === 'refresh-grace-revoked') {
          return { status: 400, data: { error: 'invalid_grant' } };
        }
        return { status: 200, data: { access_token: 'access-ada' } };
      }
      if (url === FREEBUSY_URL) {
        return { status: 200, data: { calendars: { primary: { busy: [] } } } };
      }
      throw new Error(`unexpected axios url ${url}`);
    });

    const res = await request(app)
      .post(`/api/plans/${planId}/free-busy`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ startDate: '2026-08-01', endDate: '2026-08-01' });
    expect(res.status).toBe(200);
    const byName = Object.fromEntries(res.body.members.map((row) => [row.name, row.connected]));
    expect(byName['Ada Lovelace']).toBe(true);
    expect(byName['Grace Hopper']).toBe(false);
    expect(res.body.days[0].free.map((row) => row.name)).toEqual(['Ada Lovelace']);
    expect(res.body.days[0].notConnected.map((row) => row.name)).toEqual(['Grace Hopper']);
    expect(await calendarConnected(grace.userId)).toBe(false);
  });

  test('hour granularity lists hourly free and busy people', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada-fb-hour@example.com',
    });
    const planId = await createPlan(ada.token);
    await saveRefreshToken(ada.userId, 'refresh-ada');
    axios.post.mockImplementation(async (url) => {
      if (url === TOKEN_URL) {
        return { status: 200, data: { access_token: 'access-ada' } };
      }
      if (url === FREEBUSY_URL) {
        return {
          status: 200,
          data: {
            calendars: {
              primary: {
                busy: [{
                  start: '2026-08-01T10:00:00.000Z',
                  end: '2026-08-01T11:00:00.000Z',
                }],
              },
            },
          },
        };
      }
      throw new Error(`unexpected axios url ${url}`);
    });

    const res = await request(app)
      .post(`/api/plans/${planId}/free-busy`)
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        startDate: '2026-08-01',
        endDate: '2026-08-01',
        windowStart: '09:00',
        windowEnd: '12:00',
        granularity: 'hour',
      });
    expect(res.status).toBe(200);
    expect(res.body.hours.map((row) => `${row.start}-${row.end}`)).toEqual([
      '09:00-10:00',
      '10:00-11:00',
      '11:00-12:00',
    ]);
    expect(res.body.hours[0].free.map((row) => row.name)).toEqual(['Ada Lovelace']);
    expect(res.body.hours[1].busy.map((row) => row.name)).toEqual(['Ada Lovelace']);
    expect(res.body.hours[2].free.map((row) => row.name)).toEqual(['Ada Lovelace']);
  });
});
