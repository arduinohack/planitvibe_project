jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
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

jest.setTimeout(30000);

let mongo;
let savedXaiKey;

function modelPayload(fields) {
  return {
    data: {
      output: [
        {
          type: 'message',
          content: [{ type: 'output_text', text: JSON.stringify(fields) }],
        },
      ],
    },
  };
}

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
  const userId = loginRes.body.user._id;
  await User.updateOne({ _id: userId }, { $set: { aiCredits: 20 } });
  return {
    token: loginRes.body.token,
    userId,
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
  const inviteRes = await request(app)
    .post(`/api/plans/${planId}/invite`)
    .set('Authorization', `Bearer ${ownerToken}`)
    .send({ email, role });
  expect(inviteRes.status).toBe(201);
  const acceptRes = await request(app)
    .post(`/api/invites/invitations/${inviteRes.body.invitation._id}/respond`)
    .set('Authorization', `Bearer ${memberToken}`)
    .send({ status: 'accepted' });
  expect(acceptRes.status).toBe(200);
}

beforeAll(async () => {
  savedXaiKey = process.env.XAI_API_KEY;
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

beforeEach(() => {
  delete process.env.XAI_API_KEY;
});

afterEach(async () => {
  jest.restoreAllMocks();
  delete process.env.XAI_API_KEY;
  await Promise.all([
    User.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    Invitation.deleteMany({}),
    Event.deleteMany({}),
  ]);
});

afterAll(async () => {
  if (savedXaiKey === undefined) delete process.env.XAI_API_KEY;
  else process.env.XAI_API_KEY = savedXaiKey;
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('parse confirmation', () => {
  test('a flight confirmation returns only the values in the text and saves nothing', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    const text = [
      'Thanks for booking.',
      'Confirmation code: ABC123',
      'From: JFK',
      'To: LAX',
      'Departure: 2026-07-02 08:15',
      'Arrival: 2026-07-02 11:40',
    ].join('\n');

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ text, type: 'flight' });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({
      bookingReference: 'ABC123',
      origin: 'JFK',
      originCode: 'JFK',
      destination: 'LAX',
      destinationCode: 'LAX',
      start: '2026-07-02T08:15',
      end: '2026-07-02T11:40',
    });
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a hotel confirmation returns the name, reference, and dates that are written', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    const grace = await registerAndLogin({
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, grace.token, planId, 'grace@example.com', 'Collaborator');

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${grace.token}`)
      .send({
        type: 'lodging',
        text: [
          'Hotel: Hilton Paris',
          'Booking reference: H9981',
          'Check-in: July 2, 2026',
          'Check-out: July 5, 2026',
          'From: JFK',
        ].join('\n'),
      });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({
      name: 'Hilton Paris',
      bookingReference: 'H9981',
      start: '2026-07-02',
      end: '2026-07-05',
    });
    expect(parsed.body.origin).toBeUndefined();
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('text with no labeled values returns no_fields', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        text: 'Your trip to Paris starts soon. Please arrive early.',
        type: 'flight',
      });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({ error: 'no_fields' });
  });

  test('a guest is 403 and a missing token is 401', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    const sam = await registerAndLogin({
      firstName: 'Sam',
      lastName: 'Guest',
      email: 'sam@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, sam.token, planId, 'sam@example.com', 'Guest');

    const denied = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${sam.token}`)
      .send({ text: 'Confirmation code: ABC123', type: 'flight' });
    expect(denied.status).toBe(403);
    expect(denied.body.message).toBe('Only Owner or Collaborator can parse a confirmation');

    const missing = await request(app)
      .post('/api/activities/parse-confirmation')
      .send({ text: 'Confirmation code: ABC123', type: 'flight' });
    expect(missing.status).toBe(401);
    expect(missing.body.message).toBe('No token, authorization denied');
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a flight with a model key returns only values written in the text', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    const text = [
      'Confirmation: CONF-88',
      'Booking reference: ABC123',
      'From: JFK',
      'To: LAX',
      'Departure: 2026-07-02 08:15',
      'Arrival: 2026-07-02 11:40',
    ].join('\n');
    process.env.XAI_API_KEY = 'test-key';
    const post = jest.spyOn(axios, 'post').mockResolvedValue(modelPayload({
      bookingReference: 'ABC123',
      confirmation: 'CONF-88',
      origin: 'New York',
      destination: 'LAX',
      start: '2026-07-02T08:15',
      end: '1999-01-01T00:00',
    }));

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ text, type: 'flight' });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({
      bookingReference: 'ABC123',
      confirmation: 'CONF-88',
      destination: 'LAX',
      destinationCode: 'LAX',
      start: '2026-07-02T08:15',
    });
    expect(parsed.body.origin).toBeUndefined();
    expect(parsed.body.end).toBeUndefined();
    expect(post).toHaveBeenCalledTimes(1);
    expect(post.mock.calls[0][0]).toBe('https://api.x.ai/v1/responses');
    expect(post.mock.calls[0][1].model).toBe('grok-4.7');
    expect(post.mock.calls[0][1].input).toContain(text);
    expect(post.mock.calls[0][2].headers.Authorization).toBe('Bearer test-key');
    expect(post.mock.calls[0][2].timeout).toBe(60000);
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a model failure still returns the labeled parser result and saves nothing', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    const text = [
      'Confirmation code: ABC123',
      'From: JFK',
      'To: LAX',
      'Departure: 2026-07-02 08:15',
      'Arrival: 2026-07-02 11:40',
    ].join('\n');
    process.env.XAI_API_KEY = 'test-key';
    jest.spyOn(axios, 'post').mockRejectedValue(new Error('network down'));

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ text, type: 'flight' });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({
      bookingReference: 'ABC123',
      origin: 'JFK',
      originCode: 'JFK',
      destination: 'LAX',
      destinationCode: 'LAX',
      start: '2026-07-02T08:15',
      end: '2026-07-02T11:40',
    });
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a model timeout with no labeled values returns timeout and saves nothing', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    process.env.XAI_API_KEY = 'test-key';
    jest.spyOn(axios, 'post').mockRejectedValue(
      Object.assign(new Error('timeout of 60000ms exceeded'), { code: 'ECONNABORTED' }),
    );

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        text: 'Your trip to Paris starts soon. Please arrive early.',
        type: 'flight',
      });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({ error: 'timeout' });
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a model timeout still returns labeled values and saves nothing', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    process.env.XAI_API_KEY = 'test-key';
    jest.spyOn(axios, 'post').mockRejectedValue(
      Object.assign(new Error('timeout of 60000ms exceeded'), { code: 'ECONNABORTED' }),
    );

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'flight',
        text: [
          'Confirmation code: ABC123',
          'From: JFK',
          'To: LAX',
          'Departure: 2026-07-02 08:15',
          'Arrival: 2026-07-02 11:40',
        ].join('\n'),
      });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({
      bookingReference: 'ABC123',
      origin: 'JFK',
      originCode: 'JFK',
      destination: 'LAX',
      destinationCode: 'LAX',
      start: '2026-07-02T08:15',
      end: '2026-07-02T11:40',
    });
    expect(parsed.body.error).toBeUndefined();
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('an empty model result with no labeled values returns no_fields', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    process.env.XAI_API_KEY = 'test-key';
    jest.spyOn(axios, 'post').mockResolvedValue(modelPayload({
      bookingReference: null,
      confirmation: null,
      origin: null,
      destination: null,
      originCode: null,
      destinationCode: null,
      flightNumber: null,
      start: null,
      end: null,
    }));

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        text: 'Your trip to Paris starts soon. Please arrive early.',
        type: 'flight',
      });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({ error: 'no_fields' });
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a hotel model returns the name and confirmation and no origin', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    const text = [
      'Hotel: Hilton Paris',
      'Confirmation: CONF-88',
      'Booking reference: H9981',
      'Check-in: July 2, 2026',
      'Check-out: July 5, 2026',
      'From: JFK',
    ].join('\n');
    process.env.XAI_API_KEY = 'test-key';
    const post = jest.spyOn(axios, 'post').mockResolvedValue(modelPayload({
      bookingReference: 'H9981',
      confirmation: 'CONF-88',
      name: 'Hilton Paris',
      origin: 'JFK',
      destination: 'Paris',
      start: '2026-07-02',
      end: '2026-07-05',
    }));

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ text, type: 'lodging' });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({
      name: 'Hilton Paris',
      bookingReference: 'H9981',
      confirmation: 'CONF-88',
      start: '2026-07-02',
      end: '2026-07-05',
    });
    expect(parsed.body.origin).toBeUndefined();
    expect(parsed.body.destination).toBeUndefined();
    const schema = post.mock.calls[0][1].text.format.schema;
    expect(schema.properties.origin).toBeUndefined();
    expect(schema.properties.destination).toBeUndefined();
    expect(schema.properties.name.type).toEqual(['string', 'null']);
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('train, shuttle, and cruise use the model and keep only values in the text', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    const text = [
      'Confirmation: CONF-88',
      'Booking reference: TR441',
      'Origin: Penn Station',
      'Destination: Boston',
      'Departure: 2026-07-02 08:15',
      'Arrival: 2026-07-02 11:40',
    ].join('\n');
    process.env.XAI_API_KEY = 'test-key';
    const post = jest.spyOn(axios, 'post').mockResolvedValue(modelPayload({
      bookingReference: 'TR441',
      confirmation: 'CONF-88',
      origin: 'Penn Station',
      destination: 'New York',
      start: '2026-07-02T08:15',
      end: '2026-07-02T11:40',
    }));

    for (const type of ['train', 'shuttle', 'cruise']) {
      const parsed = await request(app)
        .post('/api/activities/parse-confirmation')
        .set('Authorization', `Bearer ${ada.token}`)
        .send({ text, type });

      expect(parsed.status).toBe(200);
      expect(parsed.body).toEqual({
        bookingReference: 'TR441',
        confirmation: 'CONF-88',
        origin: 'Penn Station',
        start: '2026-07-02T08:15',
        end: '2026-07-02T11:40',
      });
      expect(parsed.body.destination).toBeUndefined();
      expect(parsed.body.name).toBeUndefined();
    }
    expect(post).toHaveBeenCalledTimes(3);
    const schema = post.mock.calls[0][1].text.format.schema;
    expect(schema.properties.origin.type).toEqual(['string', 'null']);
    expect(schema.properties.destination.type).toEqual(['string', 'null']);
    expect(schema.properties.name).toBeUndefined();
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a train with no model key keeps the labeled parser', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    const post = jest.spyOn(axios, 'post');

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'train',
        text: [
          'Booking reference: TR441',
          'From: Penn Station',
          'To: Boston',
          'Departure: 2026-07-02 08:15',
          'Arrival: 2026-07-02 11:40',
        ].join('\n'),
      });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({
      bookingReference: 'TR441',
      start: '2026-07-02T08:15',
      end: '2026-07-02T11:40',
    });
    const aliased = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({
        type: 'train_ferry',
        text: [
          'Booking reference: TR441',
          'From: Penn Station',
          'To: Boston',
          'Departure: 2026-07-02 08:15',
          'Arrival: 2026-07-02 11:40',
        ].join('\n'),
      });
    expect(aliased.status).toBe(200);
    expect(aliased.body).toEqual(parsed.body);
    expect(post).not.toHaveBeenCalled();
    expect(await Event.countDocuments({})).toBe(0);
  });

  function deltaScheduleChange() {
    return [
      'Your New Flight Info',
      'UPDATE - CHANGE',
      'Delta Air Lines',
      'Confirmation Number: HBBMCN',
      'Your flight schedule has changed. The new itinerary is below.',
      'Original',
      'Outbound',
      'DL1999',
      'Atlanta (ATL) to Hayden (HDN)',
      'Depart: Thursday, December 17, 2026 6:00 AM',
      'Arrive: Thursday, December 17, 2026 7:40 AM',
      'Return',
      'DL1888',
      'Hayden (HDN) to Atlanta (ATL)',
      'Depart: Thursday, December 24, 2026 9:00 AM',
      'Arrive: Thursday, December 24, 2026 2:30 PM',
      'New itinerary',
      'Outbound',
      'DL2063',
      'Atlanta (ATL) to Hayden (HDN)',
      'Depart: Friday, December 18, 2026 8:15 AM',
      'Arrive: Friday, December 18, 2026 10:05 AM',
      'Return',
      'DL2118',
      'Hayden (HDN) to Atlanta (ATL)',
      'Depart: Friday, December 26, 2026 11:20 AM',
      'Arrive: Friday, December 26, 2026 4:55 PM',
    ].join('\n');
  }

  function newDeltaItinerary() {
    return {
      bookingReference: 'HBBMCN',
      confirmation: 'HBBMCN',
      flightNumber: 'DL2063',
      origin: 'Atlanta',
      originCode: 'ATL',
      destination: 'Hayden',
      destinationCode: 'HDN',
      start: '2026-12-18T08:15',
      end: '2026-12-18T10:05',
      legs: [
        {
          direction: 'outbound',
          flightNumber: 'DL2063',
          origin: 'Atlanta',
          originCode: 'ATL',
          destination: 'Hayden',
          destinationCode: 'HDN',
          start: '2026-12-18T08:15',
          end: '2026-12-18T10:05',
        },
        {
          direction: 'return',
          flightNumber: 'DL2118',
          origin: 'Hayden',
          originCode: 'HDN',
          destination: 'Atlanta',
          destinationCode: 'ATL',
          start: '2026-12-26T11:20',
          end: '2026-12-26T16:55',
        },
      ],
    };
  }

  test('a Delta schedule-change notice returns the new itinerary and both legs', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ text: deltaScheduleChange(), type: 'flight' });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual(newDeltaItinerary());
    expect(JSON.stringify(parsed.body)).not.toContain('DL1999');
    expect(JSON.stringify(parsed.body)).not.toContain('2026-12-17');
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a schedule-change model keeps the new legs and the prompt describes the notice', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    const text = deltaScheduleChange();
    process.env.XAI_API_KEY = 'test-key';
    const post = jest.spyOn(axios, 'post').mockResolvedValue(modelPayload({
      bookingReference: null,
      confirmation: 'HBBMCN',
      origin: 'Atlanta',
      destination: 'Hayden',
      originCode: 'ATL',
      destinationCode: 'HDN',
      flightNumber: 'DL1999',
      start: '2026-12-17T06:00',
      end: '2026-12-17T07:40',
      legs: [],
    }));

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ text, type: 'flight' });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual(newDeltaItinerary());
    expect(post.mock.calls[0][1].input).toContain('first flight block is the new itinerary');
    expect(post.mock.calls[0][1].input).toContain(text);
    expect(post.mock.calls[0][2].timeout).toBe(60000);
    expect(await Event.countDocuments({})).toBe(0);
  });

  test('a schedule-change timeout still returns the new itinerary', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);
    process.env.XAI_API_KEY = 'test-key';
    jest.spyOn(axios, 'post').mockRejectedValue(
      Object.assign(new Error('timeout of 60000ms exceeded'), { code: 'ECONNABORTED' }),
    );

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ text: deltaScheduleChange(), type: 'flight' });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual(newDeltaItinerary());
    expect(parsed.body.error).toBeUndefined();
    expect(await Event.countDocuments({})).toBe(0);
  });

  function deltaUpdateChangeEmail() {
    return [
      'Delta',
      '*******554',
      'SkyMiles Member',
      'Dear Traveler,',
      'We sincerely apologize for the inconvenience, but there has been an update to your upcoming trip to Hayden (Trip Confirmation #HBBMCN ) was changed. You have an earlier arrival for your trip from Hayden to Atlanta. Your new itinerary is below.',
      'Your New Flight Info',
      'FLIGHT/DATE    DEPART    ARRIVE',
      'UPDATE - CHANGE',
      'Delta 2063',
      'Sun, Feb 07',
      'Atlanta',
      '10:00 AM',
      'Hayden',
      '11:40 AM',
      'Delta 2063',
      'Sun, Feb 07',
      'Atlanta',
      '10:41 AM',
      'Hayden',
      '12:21 PM',
      'UPDATE - CHANGE',
      'Delta 2063',
      'Sat, Feb 13',
      'Hayden',
      '12:00 PM',
      'Atlanta',
      '05:10 PM',
      'Delta 2063',
      'Sat, Feb 13',
      'Hayden',
      '01:28 PM',
      'Atlanta',
      '06:38 PM',
      'FLIGHT    SEAT',
      'Delta 2063    Delta Comfort    21C, 21D',
      'Delta 2063    Delta Comfort    20C, 20D',
    ].join('\n');
  }

  test('a pasted Delta UPDATE - CHANGE email keeps the new flights', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada',
      lastName: 'Lovelace',
      email: 'ada@example.com',
    });
    await createPlan(ada.token);

    const parsed = await request(app)
      .post('/api/activities/parse-confirmation')
      .set('Authorization', `Bearer ${ada.token}`)
      .send({ text: deltaUpdateChangeEmail(), type: 'flight' });

    expect(parsed.status).toBe(200);
    expect(parsed.body).toEqual({
      bookingReference: 'HBBMCN',
      confirmation: 'HBBMCN',
      flightNumber: 'DL2063',
      origin: 'Atlanta',
      destination: 'Hayden',
      start: '2027-02-07T10:00',
      end: '2027-02-07T11:40',
      legs: [
        {
          direction: 'outbound',
          flightNumber: 'DL2063',
          origin: 'Atlanta',
          destination: 'Hayden',
          start: '2027-02-07T10:00',
          end: '2027-02-07T11:40',
        },
        {
          direction: 'return',
          flightNumber: 'DL2063',
          origin: 'Hayden',
          destination: 'Atlanta',
          start: '2027-02-13T12:00',
          end: '2027-02-13T17:10',
        },
      ],
    });
    expect(JSON.stringify(parsed.body)).not.toContain('10:41');
    expect(JSON.stringify(parsed.body)).not.toContain('12:21');
    expect(JSON.stringify(parsed.body)).not.toContain('01:28');
    expect(JSON.stringify(parsed.body)).not.toContain('06:38');
    expect(parsed.body.originCode).toBeUndefined();
    expect(await Event.countDocuments({})).toBe(0);
  });
});
