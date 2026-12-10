const jwt = require('jsonwebtoken');
const mongoose = require('mongoose');
const request = require('supertest');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const ChatMessage = require('../models/ChatMessage');
const { CHAT_TEXT_MAX } = require('../models/ChatMessage');
const { registerPresence, presenceRoom } = require('../realtime/presence');
const { CHAT_HISTORY_LIMIT } = require('../utils/planChat');

jest.setTimeout(30000);

let mongo;

function sign(userId) {
  return jwt.sign({ userId }, process.env.JWT_SECRET);
}

function emitAck(socket, event, payload) {
  return new Promise((resolve, reject) => {
    const handler = socket.handlers[event];
    if (!handler) {
      reject(new Error(`missing ${event} handler`));
      return;
    }
    let settled = false;
    const ack = (response) => {
      if (settled) return;
      settled = true;
      resolve(response);
    };
    Promise.resolve(handler(payload, ack)).catch(reject);
  });
}

function createHarness() {
  const middlewares = [];
  let connection;
  const emitted = [];
  const io = {
    use(fn) {
      middlewares.push(fn);
    },
    on(event, fn) {
      if (event === 'connection') connection = fn;
    },
    to(room) {
      return {
        emit(event, payload) {
          emitted.push({ room, event, payload });
        },
      };
    },
  };
  registerPresence(io);
  let seq = 0;
  return {
    emitted,
    async connect(token) {
      const socket = {
        id: `socket-${++seq}`,
        data: {},
        connected: true,
        rooms: new Set(),
        handlers: {},
        direct: [],
        handshake: { auth: { token }, headers: {} },
        join(room) {
          this.rooms.add(room);
        },
        leave(room) {
          this.rooms.delete(room);
        },
        on(event, fn) {
          this.handlers[event] = fn;
        },
        emit(event, payload) {
          this.direct.push({ event, payload });
        },
      };
      let failure = null;
      await middlewares[0](socket, (err) => {
        failure = err || null;
      });
      if (failure) return { socket, error: failure };
      connection(socket);
      return { socket, error: null };
    },
  };
}

async function makeUser(id, firstName, email) {
  return User.create({
    _id: id,
    firstName,
    lastName: 'Tester',
    email,
    password: 'password1',
  });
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
    ChatMessage.deleteMany({}),
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('plan chat', () => {
  test('Owner and Collaborator post; Guest can read but not post; a later join still sees the message', async () => {
    await makeUser('alice', 'Ada', 'ada@example.com');
    await makeUser('bob', 'Grace', 'grace@example.com');
    await makeUser('gus', 'Guest', 'gus@example.com');
    await makeUser('carol', 'Carol', 'carol@example.com');
    await Plan.create({
      _id: 'plan-1',
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
      ownerId: 'alice',
      timeZone: 'UTC',
    });
    await Plan.create({
      _id: 'plan-2',
      type: 'trip',
      name: 'Rome',
      destination: 'Rome',
      ownerId: 'carol',
      timeZone: 'UTC',
    });
    await PlanUser.create({ planId: 'plan-1', userId: 'bob', role: 'Collaborator' });
    await PlanUser.create({ planId: 'plan-1', userId: 'gus', role: 'Guest' });

    const harness = createHarness();
    const alice = await harness.connect(sign('alice'));
    expect(alice.error).toBeNull();
    expect(await emitAck(alice.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: true });
    expect(alice.socket.rooms.has(presenceRoom('plan-1'))).toBe(true);

    const guest = await harness.connect(sign('gus'));
    expect(await emitAck(guest.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: true });
    expect(await emitAck(guest.socket, 'sendMessage', {
      planId: 'plan-1',
      text: 'Guests cannot post',
    })).toEqual({ ok: false });
    expect(await ChatMessage.countDocuments({ planId: 'plan-1' })).toBe(0);
    expect(harness.emitted.filter((row) => row.event === 'newMessage')).toHaveLength(0);

    const posted = await emitAck(alice.socket, 'sendMessage', {
      planId: 'plan-1',
      text: '  Meet at the station  ',
    });
    expect(posted.ok).toBe(true);
    expect(posted.message).toMatchObject({
      planId: 'plan-1',
      userId: 'alice',
      name: 'Ada Tester',
      text: 'Meet at the station',
    });
    expect(typeof posted.message.id).toBe('string');
    expect(posted.message.createdAt).toEqual(expect.any(String));

    const broadcast = harness.emitted.filter((row) => row.event === 'newMessage');
    expect(broadcast).toHaveLength(1);
    expect(broadcast[0].room).toBe(presenceRoom('plan-1'));
    expect(broadcast[0].payload).toEqual(posted.message);

    const saved = await ChatMessage.find({ planId: 'plan-1' }).lean();
    expect(saved).toHaveLength(1);
    expect(saved[0].text).toBe('Meet at the station');
    expect(saved[0].userId).toBe('alice');

    const bob = await harness.connect(sign('bob'));
    expect(await emitAck(bob.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: true });
    const bobPost = await emitAck(bob.socket, 'sendMessage', {
      planId: 'plan-1',
      text: 'I will bring the list',
    });
    expect(bobPost.ok).toBe(true);
    expect(bobPost.message.name).toBe('Grace Tester');

    const carol = await harness.connect(sign('carol'));
    expect(await emitAck(carol.socket, 'sendMessage', {
      planId: 'plan-2',
      text: 'Owner without a PlanUser row',
    })).toMatchObject({ ok: true, message: { planId: 'plan-2', userId: 'carol' } });
    expect(await emitAck(carol.socket, 'sendMessage', {
      planId: 'plan-1',
      text: 'Not a member here',
    })).toEqual({ ok: false });

    const reopened = await harness.connect(sign('gus'));
    expect(await emitAck(reopened.socket, 'loadChat', { planId: 'plan-1' })).toEqual({ ok: true });
    const history = reopened.socket.direct.filter((row) => row.event === 'chatHistory');
    expect(history).toHaveLength(1);
    expect(history[0].payload.planId).toBe('plan-1');
    expect(history[0].payload.messages.map((row) => row.text)).toEqual([
      'Meet at the station',
      'I will bring the list',
    ]);
    expect(history[0].payload.messages[0].name).toBe('Ada Tester');
  });

  test('history is the latest 50 messages in time order', async () => {
    expect(CHAT_HISTORY_LIMIT).toBe(50);
    await makeUser('alice', 'Ada', 'ada-history@example.com');
    await Plan.create({
      _id: 'plan-1',
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
      ownerId: 'alice',
      timeZone: 'UTC',
    });
    const rows = [];
    for (let index = 0; index < 51; index += 1) {
      rows.push({
        planId: 'plan-1',
        userId: 'alice',
        text: `m${index}`,
        createdAt: new Date(Date.UTC(2026, 0, 1, 0, 0, index)),
      });
    }
    await ChatMessage.insertMany(rows);

    const harness = createHarness();
    const alice = await harness.connect(sign('alice'));
    expect(await emitAck(alice.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: true });
    const history = alice.socket.direct.find((row) => row.event === 'chatHistory');
    expect(history.payload.messages).toHaveLength(50);
    expect(history.payload.messages[0].text).toBe('m1');
    expect(history.payload.messages[49].text).toBe('m50');
  });

  test('blank and over-long text is not saved', async () => {
    await makeUser('alice', 'Ada', 'ada-text@example.com');
    await Plan.create({
      _id: 'plan-1',
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
      ownerId: 'alice',
      timeZone: 'UTC',
    });
    const harness = createHarness();
    const alice = await harness.connect(sign('alice'));
    expect(await emitAck(alice.socket, 'sendMessage', { planId: 'plan-1', text: '   ' }))
      .toEqual({ ok: false });
    expect(await emitAck(alice.socket, 'sendMessage', {
      planId: 'plan-1',
      text: 'a'.repeat(CHAT_TEXT_MAX + 1),
    })).toEqual({ ok: false });
    expect(await emitAck(alice.socket, 'sendMessage', { planId: 'plan-1' }))
      .toEqual({ ok: false });
    expect(await ChatMessage.countDocuments({})).toBe(0);
    expect(harness.emitted.filter((row) => row.event === 'newMessage')).toHaveLength(0);
  });

  test('an outsider cannot join, post, or load chat', async () => {
    await makeUser('alice', 'Ada', 'ada-out@example.com');
    await makeUser('eve', 'Eve', 'eve@example.com');
    await Plan.create({
      _id: 'plan-1',
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
      ownerId: 'alice',
      timeZone: 'UTC',
    });
    const harness = createHarness();
    const eve = await harness.connect(sign('eve'));
    expect(await emitAck(eve.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: false });
    expect(eve.socket.rooms.size).toBe(0);
    expect(await emitAck(eve.socket, 'sendMessage', { planId: 'plan-1', text: 'Hello' }))
      .toEqual({ ok: false });
    expect(await emitAck(eve.socket, 'loadChat', { planId: 'plan-1' })).toEqual({ ok: false });
    expect(eve.socket.direct.filter((row) => row.event === 'chatHistory')).toHaveLength(0);
    expect(await ChatMessage.countDocuments({})).toBe(0);
  });
});

describe('GET /api/plans/:planId/chat', () => {
  test('a member can read recent messages and an outsider cannot', async () => {
    await makeUser('alice', 'Ada', 'ada-rest@example.com');
    await makeUser('gus', 'Guest', 'gus-rest@example.com');
    await makeUser('eve', 'Eve', 'eve-rest@example.com');
    await Plan.create({
      _id: 'plan-1',
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
      ownerId: 'alice',
      timeZone: 'UTC',
    });
    await PlanUser.create({ planId: 'plan-1', userId: 'gus', role: 'Guest' });
    await ChatMessage.create({
      planId: 'plan-1',
      userId: 'alice',
      text: 'Saved before restart',
      createdAt: new Date('2026-01-01T00:00:00.000Z'),
    });

    const missingToken = await request(app).get('/api/plans/plan-1/chat');
    expect(missingToken.status).toBe(401);

    const missingPlan = await request(app)
      .get('/api/plans/missing-plan/chat')
      .set('Authorization', `Bearer ${sign('alice')}`);
    expect(missingPlan.status).toBe(404);

    const outsider = await request(app)
      .get('/api/plans/plan-1/chat')
      .set('Authorization', `Bearer ${sign('eve')}`);
    expect(outsider.status).toBe(403);

    const guest = await request(app)
      .get('/api/plans/plan-1/chat')
      .set('Authorization', `Bearer ${sign('gus')}`);
    expect(guest.status).toBe(200);
    expect(guest.body.messages).toHaveLength(1);
    expect(guest.body.messages[0]).toMatchObject({
      planId: 'plan-1',
      userId: 'alice',
      name: 'Ada Tester',
      text: 'Saved before restart',
    });
  });
});
