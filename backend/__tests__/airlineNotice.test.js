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
const ActivityRevision = require('../models/ActivityRevision');
const { Event } = require('../models/Event');
const AiUsage = require('../models/AiUsage');
const { getBalance } = require('../utils/aiCredits');
const { XAI_ENDPOINT, matchNoticeLegs } = require('../utils/airlineNotice');

jest.setTimeout(60000);

const SERVER_KEY = 'server-xai-key-should-be-fallback';
const ZONE = 'America/New_York';
const OLD_OUT_START = '2027-02-07T15:41:00.000Z';
const OLD_OUT_END = '2027-02-07T17:21:00.000Z';
const NEW_OUT_START = '2027-02-07T15:00:00.000Z';
const NEW_OUT_END = '2027-02-07T16:40:00.000Z';
const OLD_RET_START = '2027-02-13T18:28:00.000Z';
const OLD_RET_END = '2027-02-13T23:38:00.000Z';

let mongo;
const previousXai = process.env.XAI_API_KEY;
const previousSecret = process.env.AI_KEY_ENCRYPTION_SECRET;

function bearer(token) {
  return { Authorization: `Bearer ${token}` };
}

function modelPayload(fields) {
  return {
    status: 200,
    data: { output_text: JSON.stringify(fields) },
  };
}

function noticeText() {
  return [
    'Dear Traveler,',
    'Trip Confirmation #HBBMCN',
    'Your New Flight Info',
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
  ].join('\n');
}

function outboundUpdate(activityId, end) {
  return {
    activityId,
    reason: 'Schedule change',
    flightNumber: 'DL2063',
    origin: 'Atlanta',
    destination: 'Hayden',
    start: '2027-02-07T10:00',
    end: end || '2027-02-07T11:40',
    bookingReference: 'HBBMCN',
  };
}

function returnUpdate(activityId) {
  return {
    activityId,
    reason: 'Schedule change',
    flightNumber: 'DL2063',
    origin: 'Hayden',
    destination: 'Atlanta',
    start: '2027-02-13T12:00',
    end: '2027-02-13T17:10',
    bookingReference: 'HBBMCN',
  };
}

function xaiCalls() {
  return axios.post.mock.calls.filter((call) => call[0] === XAI_ENDPOINT);
}

function extractedLeg(fields) {
  return {
    flightNumber: 'DL2063',
    date: '2027-02-07',
    origin: 'Atlanta',
    destination: 'Hayden',
    originCode: '',
    destinationCode: '',
    start: '2027-02-07T10:00',
    end: '2027-02-07T11:40',
    confirmation: 'HBBMCN',
    ...fields,
  };
}

function returnLeg() {
  return extractedLeg({
    date: '2027-02-13',
    origin: 'Hayden',
    destination: 'Atlanta',
    start: '2027-02-13T12:00',
    end: '2027-02-13T17:10',
  });
}

function storedFlight(id, fields) {
  return {
    _id: id,
    type: 'flight',
    bookingReference: fields.bookingReference || '',
    startTime: fields.departure,
    endTime: fields.arrival,
    startTimeZone: ZONE,
    endTimeZone: ZONE,
    legs: [{
      origin: fields.origin,
      destination: fields.destination,
      originCode: fields.originCode || '',
      destinationCode: fields.destinationCode || '',
      originTimeZone: ZONE,
      destinationTimeZone: ZONE,
      flightNumber: fields.flightNumber || '',
      departure: fields.departure,
      arrival: fields.arrival,
    }],
  };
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

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set(bearer(token))
    .send({
      type: 'trip',
      name: 'Hayden trip',
      destination: 'Hayden',
      timeZone: ZONE,
      startDate: '2027-02-07T00:00:00.000Z',
      endDate: '2027-02-14T00:00:00.000Z',
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

async function setCredits(userId, aiCredits) {
  await User.updateOne(
    { _id: userId },
    { $set: { aiCredits, monthlyCredits: aiCredits, purchasedCredits: 0 } },
  );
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

function leg(fields) {
  return {
    originTimeZone: ZONE,
    destinationTimeZone: ZONE,
    flightNumber: 'DL2063',
    ...fields,
  };
}

async function addFlight(token, planId, name, confirmation, flightLeg, bookingReference) {
  const payload = {
    planId,
    name,
    type: 'flight',
    confirmation,
    startTimeZone: ZONE,
    endTimeZone: ZONE,
    legs: [flightLeg],
  };
  if (bookingReference) payload.bookingReference = bookingReference;
  const res = await request(app)
    .post('/api/activities')
    .set(bearer(token))
    .send(payload);
  expect(res.status).toBe(201);
  return res.body._id;
}

async function seedFlights(token, planId) {
  const outboundId = await addFlight(
    token,
    planId,
    'Atlanta to Hayden',
    'HBBMCN',
    leg({
      origin: 'Atlanta',
      originCode: 'ATL',
      destination: 'Hayden',
      destinationCode: 'HDN',
      departure: OLD_OUT_START,
      arrival: OLD_OUT_END,
    }),
    'OLDCODE',
  );
  const returnId = await addFlight(
    token,
    planId,
    'Hayden to Atlanta',
    'HBBMCN',
    leg({
      origin: 'Hayden',
      originCode: 'HDN',
      destination: 'Atlanta',
      destinationCode: 'ATL',
      departure: OLD_RET_START,
      arrival: OLD_RET_END,
    }),
  );
  const hotel = await request(app)
    .post('/api/activities')
    .set(bearer(token))
    .send({
      planId,
      name: 'Hayden lodge',
      type: 'lodging',
      location: 'Hayden',
      startTime: '2027-02-07T23:00:00.000Z',
      endTime: '2027-02-08T15:00:00.000Z',
    });
  expect(hotel.status).toBe(201);
  return { outboundId, returnId, hotelId: hotel.body._id };
}

function matchPath(planId) {
  return `/api/plans/${planId}/match-airline-notice`;
}

function applyPath(planId) {
  return `/api/plans/${planId}/match-airline-notice/apply`;
}

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

beforeEach(() => {
  process.env.AI_KEY_ENCRYPTION_SECRET = '0123456789abcdef0123456789abcdef';
  process.env.XAI_API_KEY = SERVER_KEY;
  axios.post.mockReset();
  axios.get.mockReset();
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
    ActivityRevision.deleteMany({}),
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

describe('airline notice match', () => {
  test('a Delta change notice proposes both flights and does not write', async () => {
    const owner = await registerAndLogin('ada-notice@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 5);
    const seeded = await seedFlights(owner.token, planId);
    const notice = noticeText();
    axios.post.mockImplementation((url) => {
      if (url === XAI_ENDPOINT) {
        return Promise.resolve(modelPayload({
          legs: [
            extractedLeg({ flightNumber: 'dl 2063' }),
            returnLeg(),
            extractedLeg({
              flightNumber: 'DL999',
              date: '2027-02-08',
              origin: 'Denver',
              destination: 'Seattle',
              start: '2027-02-08T09:00',
              end: '2027-02-08T11:30',
            }),
          ],
        }));
      }
      return Promise.resolve({ status: 500, data: {} });
    });

    const missing = await request(app)
      .post(matchPath(planId))
      .set(bearer(owner.token))
      .send({});
    expect(missing.status).toBe(400);
    expect(missing.body.message).toBe('Text is required');

    const matched = await request(app)
      .post(matchPath(planId))
      .set(bearer(owner.token))
      .send({ text: notice });
    expect(matched.status).toBe(200);
    expect(matched.body.message).toBeUndefined();
    expect(matched.body.updates).toEqual([
      outboundUpdate(seeded.outboundId),
      returnUpdate(seeded.returnId),
    ]);
    expect(matched.body.unmatched).toEqual([{
      flightNumber: 'DL999',
      origin: 'Denver',
      destination: 'Seattle',
      start: '2027-02-08T09:00',
      end: '2027-02-08T11:30',
      reason: 'Not on this plan',
    }]);
    expect(xaiCalls()).toHaveLength(1);
    const sent = xaiCalls()[0];
    expect(sent[2].timeout).toBe(90000);
    expect(sent[1].model).toBe('grok-4.7');
    expect(sent[1].temperature).toBe(0);
    expect(sent[1].reasoning).toEqual({ effort: 'low' });
    expect(sent[1].input).toContain(notice);
    expect(sent[1].input).not.toContain(seeded.outboundId);
    expect(sent[1].input).not.toContain(seeded.returnId);
    expect(sent[1].input).not.toContain(seeded.hotelId);
    expect(sent[1].input).not.toContain('Flights (id |');
    expect(sent[1].input).not.toContain('2027-02-07T10:41');
    expect(sent[1].input).not.toContain('OLDCODE');
    expect(sent[1].input).toContain('Trip Confirmation #HBBMCN');
    expect(sent[1].input).toContain('means confirmation is HBBMCN');
    expect(sent[1].text.format.name).toBe('airline_notice_legs');
    const legSchema = sent[1].text.format.schema.properties.legs.items;
    expect(legSchema.required).toEqual([
      'flightNumber',
      'date',
      'origin',
      'destination',
      'originCode',
      'destinationCode',
      'start',
      'end',
      'confirmation',
    ]);
    expect(legSchema.properties.confirmation).toEqual({ type: 'string' });
    expect(sent[1].text.format.schema.properties.updates).toBeUndefined();

    const outbound = await Event.findById(seeded.outboundId).lean();
    const inbound = await Event.findById(seeded.returnId).lean();
    expect(new Date(outbound.startTime).toISOString()).toBe(OLD_OUT_START);
    expect(new Date(inbound.startTime).toISOString()).toBe(OLD_RET_START);
    expect(await Event.countDocuments({ planId })).toBe(3);
    expect(await getBalance(owner.userId)).toBe(4);
  });

  test('accepted updates are saved and rejected flights stay put', async () => {
    const owner = await registerAndLogin('ada-apply@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 2);
    const seeded = await seedFlights(owner.token, planId);

    const empty = await request(app)
      .post(applyPath(planId))
      .set(bearer(owner.token))
      .send({ updates: [] });
    expect(empty.status).toBe(400);
    expect(empty.body.message).toBe('Choose at least one change');

    const foreign = await request(app)
      .post(applyPath(planId))
      .set(bearer(owner.token))
      .send({ updates: [outboundUpdate('not-a-flight'), returnUpdate(seeded.returnId)] });
    expect(foreign.status).toBe(400);
    expect(foreign.body.message).toBe('Choose a flight on this plan');

    const applied = await request(app)
      .post(applyPath(planId))
      .set(bearer(owner.token))
      .send({ updates: [outboundUpdate(seeded.outboundId)] });
    expect(applied.status).toBe(200);
    expect(applied.body.updated).toEqual([seeded.outboundId]);
    expect(xaiCalls()).toHaveLength(0);

    const outbound = await Event.findById(seeded.outboundId).lean();
    const inbound = await Event.findById(seeded.returnId).lean();
    expect(new Date(outbound.startTime).toISOString()).toBe(NEW_OUT_START);
    expect(new Date(outbound.endTime).toISOString()).toBe(NEW_OUT_END);
    expect(new Date(outbound.legs[0].departure).toISOString()).toBe(NEW_OUT_START);
    expect(new Date(outbound.legs[0].arrival).toISOString()).toBe(NEW_OUT_END);
    expect(outbound.legs[0].originCode).toBe('ATL');
    expect(outbound.legs[0].destinationCode).toBe('HDN');
    expect(outbound.legs[0].flightNumber).toBe('DL2063');
    expect(outbound.bookingReference).toBe('HBBMCN');
    expect(outbound.confirmation).toBe('HBBMCN');
    expect(new Date(inbound.startTime).toISOString()).toBe(OLD_RET_START);
    expect(new Date(inbound.endTime).toISOString()).toBe(OLD_RET_END);
    expect(inbound.legs[0].originCode).toBe('HDN');
    expect(inbound.legs[0].destinationCode).toBe('ATL');
    expect(inbound.bookingReference || '').toBe('');
    expect(await Event.countDocuments({ planId })).toBe(3);
    expect(await getBalance(owner.userId)).toBe(2);

    const history = await request(app)
      .get(`/api/activities/${seeded.outboundId}/history`)
      .set(bearer(owner.token));
    expect(history.status).toBe(200);
    const update = history.body.find((row) => row.action === 'update');
    expect(update).toBeTruthy();
    expect(new Date(update.snapshot.startTime).toISOString()).toBe(NEW_OUT_START);
    expect(new Date(update.snapshot.legs[0].arrival).toISOString()).toBe(NEW_OUT_END);
    expect(update.snapshot.bookingReference).toBe('HBBMCN');
    expect(update.snapshot.confirmation).toBe('HBBMCN');
    const returnUpdates = await ActivityRevision.countDocuments({
      eventId: seeded.returnId,
      action: 'update',
    });
    expect(returnUpdates).toBe(0);
  });

  test('an empty extraction returns no flight details and does not write', async () => {
    const owner = await registerAndLogin('ada-empty@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 3);
    const seeded = await seedFlights(owner.token, planId);
    axios.post.mockResolvedValue(modelPayload({ legs: [] }));

    const matched = await request(app)
      .post(matchPath(planId))
      .set(bearer(owner.token))
      .send({ text: 'Thanks for staying with us. Your room is ready.' });
    expect(matched.status).toBe(200);
    expect(matched.body).toEqual({ error: 'no_fields' });
    const outbound = await Event.findById(seeded.outboundId).lean();
    expect(new Date(outbound.startTime).toISOString()).toBe(OLD_OUT_START);
    expect(await Event.countDocuments({ planId })).toBe(3);
    expect(await getBalance(owner.userId)).toBe(3);
  });

  test('a model timeout returns timeout and leaves the flights unchanged', async () => {
    const owner = await registerAndLogin('ada-timeout@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 3);
    const seeded = await seedFlights(owner.token, planId);
    const error = new Error('timeout of 90000ms exceeded');
    error.code = 'ECONNABORTED';
    axios.post.mockRejectedValue(error);
    const spy = jest.spyOn(console, 'error').mockImplementation(() => {});

    const matched = await request(app)
      .post(matchPath(planId))
      .set(bearer(owner.token))
      .send({ text: noticeText() });
    expect(matched.status).toBe(200);
    expect(matched.body).toEqual({ error: 'timeout' });
    expect(spy).toHaveBeenCalledWith('Airline notice model failed:', 'timeout');
    spy.mockRestore();

    const outbound = await Event.findById(seeded.outboundId).lean();
    expect(new Date(outbound.startTime).toISOString()).toBe(OLD_OUT_START);
    expect(await getBalance(owner.userId)).toBe(3);
  });

  test('a plan with no flights lists the extracted legs as unmatched', async () => {
    const owner = await registerAndLogin('ada-none@example.com', 'Ada');
    const planId = await createPlan(owner.token);
    await setCredits(owner.userId, 3);
    axios.post.mockResolvedValue(modelPayload({
      legs: [extractedLeg(), returnLeg()],
    }));
    const matched = await request(app)
      .post(matchPath(planId))
      .set(bearer(owner.token))
      .send({ text: noticeText() });
    expect(matched.status).toBe(200);
    expect(matched.body.message).toBe('No matching flights');
    expect(matched.body.updates).toEqual([]);
    expect(matched.body.unmatched).toEqual([
      {
        flightNumber: 'DL2063',
        origin: 'Atlanta',
        destination: 'Hayden',
        start: '2027-02-07T10:00',
        end: '2027-02-07T11:40',
        reason: 'Not on this plan',
      },
      {
        flightNumber: 'DL2063',
        origin: 'Hayden',
        destination: 'Atlanta',
        start: '2027-02-13T12:00',
        end: '2027-02-13T17:10',
        reason: 'Not on this plan',
      },
    ]);
    expect(xaiCalls()).toHaveLength(1);
    expect(await getBalance(owner.userId)).toBe(2);
  });

  test('a guest cannot match or apply a notice', async () => {
    const owner = await registerAndLogin('ada-guest-notice@example.com', 'Ada');
    const guest = await registerAndLogin('sam-guest-notice@example.com', 'Sam');
    const planId = await createPlan(owner.token);
    await acceptRole(owner.token, guest.token, planId, 'sam-guest-notice@example.com', 'Guest');
    await setCredits(guest.userId, 5);
    const seeded = await seedFlights(owner.token, planId);

    const matched = await request(app)
      .post(matchPath(planId))
      .set(bearer(guest.token))
      .send({ text: noticeText() });
    expect(matched.status).toBe(403);
    expect(matched.body.message).toBe('Only Owner or Collaborator can match an airline notice');

    const applied = await request(app)
      .post(applyPath(planId))
      .set(bearer(guest.token))
      .send({ updates: [outboundUpdate(seeded.outboundId)] });
    expect(applied.status).toBe(403);
    expect(applied.body.message).toBe('Only Owner or Collaborator can match an airline notice');
    expect(xaiCalls()).toHaveLength(0);
    const outbound = await Event.findById(seeded.outboundId).lean();
    expect(new Date(outbound.startTime).toISOString()).toBe(OLD_OUT_START);
  });
});

describe('airline notice local match', () => {
  const outboundFields = {
    origin: 'Atlanta',
    destination: 'Hayden',
    originCode: 'ATL',
    destinationCode: 'HDN',
    departure: OLD_OUT_START,
    arrival: OLD_OUT_END,
  };

  test('flight number and date wins over another flight with the same cities', () => {
    const matched = matchNoticeLegs(
      [extractedLeg({ originCode: 'ATL', destinationCode: 'HDN' })],
      [
        storedFlight('cities', { ...outboundFields, flightNumber: 'DL1' }),
        storedFlight('number', { ...outboundFields, flightNumber: 'DL2063' }),
      ],
    );
    expect(matched.matches.map((row) => row.activityId)).toEqual(['number']);
    expect(matched.matches[0].bookingReference).toBe('HBBMCN');
    expect(matched.matches[0].start).toBe('2027-02-07T10:00');
    expect(matched.unmatched).toEqual([]);
  });

  test('airport codes and date match when the flight number differs', () => {
    const matched = matchNoticeLegs(
      [extractedLeg({ flightNumber: 'DL9999', originCode: 'ATL', destinationCode: 'HDN' })],
      [storedFlight('codes', { ...outboundFields, flightNumber: 'DL1' })],
    );
    expect(matched.matches.map((row) => row.activityId)).toEqual(['codes']);
    expect(matched.unmatched).toEqual([]);
  });

  test('city names and date match when the number and codes do not', () => {
    const matched = matchNoticeLegs(
      [extractedLeg({ flightNumber: '', originCode: '', destinationCode: '' })],
      [storedFlight('names', {
        ...outboundFields,
        flightNumber: 'DL1',
        originCode: '',
        destinationCode: '',
      })],
    );
    expect(matched.matches.map((row) => row.activityId)).toEqual(['names']);
    expect(matched.unmatched).toEqual([]);
  });

  test('legs with no saved flight are unmatched', () => {
    const matched = matchNoticeLegs([extractedLeg(), returnLeg()], []);
    expect(matched.matches).toEqual([]);
    expect(matched.unmatched.map((row) => row.start)).toEqual([
      '2027-02-07T10:00',
      '2027-02-13T12:00',
    ]);
  });

  test('a second leg on the same date is offered to the remaining flight', () => {
    const matched = matchNoticeLegs(
      [
        extractedLeg(),
        extractedLeg({
          flightNumber: 'DL9999',
          origin: 'Boston',
          destination: 'Miami',
          originCode: '',
          destinationCode: '',
          start: '2027-02-07T15:00',
          end: '2027-02-07T18:00',
        }),
      ],
      [
        storedFlight('clear', { ...outboundFields, flightNumber: 'DL2063' }),
        storedFlight('same-day', {
          origin: 'Denver',
          destination: 'Chicago',
          originCode: 'DEN',
          destinationCode: 'ORD',
          flightNumber: 'UA100',
          departure: '2027-02-08T02:30:00.000Z',
          arrival: '2027-02-08T04:00:00.000Z',
        }),
        storedFlight('other-day', {
          ...outboundFields,
          flightNumber: 'DL1',
          departure: OLD_RET_START,
          arrival: OLD_RET_END,
        }),
      ],
      ZONE,
    );
    expect(matched.matches.map((row) => row.activityId)).toEqual(['clear']);
    expect(matched.dateOptions).toEqual([{
      flightNumber: 'DL9999',
      origin: 'Boston',
      destination: 'Miami',
      start: '2027-02-07T15:00',
      end: '2027-02-07T18:00',
      bookingReference: 'HBBMCN',
      date: '2027-02-07',
      candidates: [{
        activityId: 'same-day',
        flightNumber: 'UA100',
        origin: 'Denver',
        destination: 'Chicago',
        start: '2027-02-07T21:30',
        end: '2027-02-07T23:00',
      }],
    }]);
    expect(matched.unmatched).toEqual([]);
  });

  test('a leg with no flight on that date stays unmatched', () => {
    const matched = matchNoticeLegs(
      [extractedLeg({
        flightNumber: 'DL9999',
        date: '2027-02-08',
        origin: 'Denver',
        destination: 'Seattle',
        originCode: '',
        destinationCode: '',
        start: '2027-02-08T09:00',
        end: '2027-02-08T11:30',
        confirmation: '',
      })],
      [
        storedFlight('other-day', { ...outboundFields, flightNumber: 'DL2063' }),
        {
          _id: 'hotel',
          type: 'lodging',
          startTime: '2027-02-08T15:00:00.000Z',
          endTime: '2027-02-08T20:00:00.000Z',
        },
      ],
      ZONE,
    );
    expect(matched.matches).toEqual([]);
    expect(matched.dateOptions).toEqual([]);
    expect(matched.unmatched).toEqual([{
      flightNumber: 'DL9999',
      origin: 'Denver',
      destination: 'Seattle',
      start: '2027-02-08T09:00',
      end: '2027-02-08T11:30',
      reason: 'Not on this plan',
    }]);
  });
});
