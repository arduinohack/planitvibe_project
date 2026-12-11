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
const { registerPresence, presenceRoom, chatRoom } = require('../realtime/presence');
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
    expect(broadcast[0].room).toBe(chatRoom('plan-1'));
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

describe('guest chat mode', () => {
  async function seed() {
    await makeUser('alice', 'Ada', 'ada-mode@example.com');
    await makeUser('bob', 'Grace', 'grace-mode@example.com');
    await makeUser('gus', 'Guest', 'gus-mode@example.com');
    await makeUser('eve', 'Eve', 'eve-mode@example.com');
    const plan = await Plan.create({
      _id: 'plan-1',
      type: 'trip',
      name: 'Paris',
      destination: 'Paris',
      ownerId: 'alice',
      timeZone: 'UTC',
    });
    await PlanUser.create({ planId: 'plan-1', userId: 'bob', role: 'Collaborator' });
    await PlanUser.create({ planId: 'plan-1', userId: 'gus', role: 'Guest' });
    await ChatMessage.create({
      planId: 'plan-1',
      userId: 'alice',
      text: 'Already posted',
      createdAt: new Date('2026-01-01T00:00:00.000Z'),
    });
    return plan;
  }

  function putMode(userId, mode) {
    const req = request(app)
      .put('/api/plans/plan-1/guest-chat-mode')
      .set('Authorization', `Bearer ${sign(userId)}`);
    if (mode === undefined) return req.send({});
    return req.send({ guestChatMode: mode });
  }

  test('defaults to read_only, persists, and a Guest cannot change it', async () => {
    const plan = await seed();
    expect(plan.guestChatMode).toBe('read_only');

    const missing = await request(app)
      .put('/api/plans/missing-plan/guest-chat-mode')
      .set('Authorization', `Bearer ${sign('alice')}`)
      .send({ guestChatMode: 'none' });
    expect(missing.status).toBe(404);

    const guest = await putMode('gus', 'interact');
    expect(guest.status).toBe(403);
    const outsider = await putMode('eve', 'none');
    expect(outsider.status).toBe(403);
    const invalid = await putMode('alice', 'hidden');
    expect(invalid.status).toBe(400);
    expect((await Plan.findById('plan-1')).guestChatMode).toBe('read_only');

    const owner = await putMode('alice', 'interact');
    expect(owner.status).toBe(200);
    expect(owner.body.guestChatMode).toBe('interact');
    expect((await Plan.findById('plan-1')).guestChatMode).toBe('interact');

    const collaborator = await putMode('bob', 'none');
    expect(collaborator.status).toBe(200);
    expect(collaborator.body.guestChatMode).toBe('none');
    const saved = await Plan.findById('plan-1');
    expect(saved.guestChatMode).toBe('none');

    const read = await request(app)
      .get('/api/plans/plan-1')
      .set('Authorization', `Bearer ${sign('alice')}`);
    expect(read.status).toBe(200);
    expect(read.body.plan.guestChatMode).toBe('none');
  });

  test('a Guest in interact mode can send and read', async () => {
    await seed();
    await Plan.updateOne({ _id: 'plan-1' }, { guestChatMode: 'interact' });
    const harness = createHarness();
    const guest = await harness.connect(sign('gus'));
    expect(await emitAck(guest.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: true });
    expect(guest.socket.rooms.has(chatRoom('plan-1'))).toBe(true);

    const posted = await emitAck(guest.socket, 'sendMessage', {
      planId: 'plan-1',
      text: 'I can post',
    });
    expect(posted.ok).toBe(true);
    expect(posted.message).toMatchObject({
      planId: 'plan-1',
      userId: 'gus',
      text: 'I can post',
    });
    expect(harness.emitted.filter((row) => row.event === 'newMessage')).toEqual([
      expect.objectContaining({ room: chatRoom('plan-1'), payload: posted.message }),
    ]);

    const again = await harness.connect(sign('gus'));
    expect(await emitAck(again.socket, 'loadChat', { planId: 'plan-1' })).toEqual({ ok: true });
    const history = again.socket.direct.find((row) => row.event === 'chatHistory');
    expect(history.payload.messages.map((row) => row.text)).toEqual([
      'Already posted',
      'I can post',
    ]);

    const httpGuest = await request(app)
      .get('/api/plans/plan-1/chat')
      .set('Authorization', `Bearer ${sign('gus')}`);
    expect(httpGuest.status).toBe(200);
    expect(httpGuest.body.messages.map((row) => row.text)).toEqual([
      'Already posted',
      'I can post',
    ]);
  });

  test('a Guest in read_only mode can read but cannot send', async () => {
    await seed();
    await Plan.updateOne({ _id: 'plan-1' }, { guestChatMode: 'read_only' });
    const harness = createHarness();
    const guest = await harness.connect(sign('gus'));
    expect(await emitAck(guest.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: true });
    expect(guest.socket.rooms.has(chatRoom('plan-1'))).toBe(true);
    expect(await emitAck(guest.socket, 'sendMessage', {
      planId: 'plan-1',
      text: 'Still blocked',
    })).toEqual({ ok: false });
    expect(await ChatMessage.countDocuments({ planId: 'plan-1' })).toBe(1);

    expect(await emitAck(guest.socket, 'loadChat', { planId: 'plan-1' })).toEqual({ ok: true });
    const history = guest.socket.direct.filter((row) => row.event === 'chatHistory');
    expect(history[history.length - 1].payload.messages.map((row) => row.text)).toEqual([
      'Already posted',
    ]);

    const httpGuest = await request(app)
      .get('/api/plans/plan-1/chat')
      .set('Authorization', `Bearer ${sign('gus')}`);
    expect(httpGuest.status).toBe(200);
    expect(httpGuest.body.messages).toHaveLength(1);
  });

  test('a Guest in none mode cannot see or send chat; planners still can', async () => {
    await seed();
    await Plan.updateOne({ _id: 'plan-1' }, { guestChatMode: 'none' });
    const harness = createHarness();
    const guest = await harness.connect(sign('gus'));
    expect(await emitAck(guest.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: true });
    expect(guest.socket.rooms.has(presenceRoom('plan-1'))).toBe(true);
    expect(guest.socket.rooms.has(chatRoom('plan-1'))).toBe(false);
    expect(guest.socket.direct.filter((row) => row.event === 'chatHistory')).toHaveLength(0);
    expect(await emitAck(guest.socket, 'sendMessage', {
      planId: 'plan-1',
      text: 'No access',
    })).toEqual({ ok: false });
    expect(await emitAck(guest.socket, 'loadChat', { planId: 'plan-1' })).toEqual({ ok: false });
    expect(guest.socket.direct.filter((row) => row.event === 'chatHistory')).toHaveLength(0);
    expect(await ChatMessage.countDocuments({ text: 'No access' })).toBe(0);

    const alice = await harness.connect(sign('alice'));
    expect(await emitAck(alice.socket, 'join', { planId: 'plan-1' })).toEqual({ ok: true });
    expect(alice.socket.rooms.has(chatRoom('plan-1'))).toBe(true);
    const history = alice.socket.direct.find((row) => row.event === 'chatHistory');
    expect(history.payload.messages.map((row) => row.text)).toEqual(['Already posted']);
    const posted = await emitAck(alice.socket, 'sendMessage', {
      planId: 'plan-1',
      text: 'Planners still post',
    });
    expect(posted.ok).toBe(true);
    expect(harness.emitted.filter((row) => row.event === 'newMessage')[0].room)
      .toBe(chatRoom('plan-1'));

    const bob = await harness.connect(sign('bob'));
    expect(await emitAck(bob.socket, 'loadChat', { planId: 'plan-1' })).toEqual({ ok: true });
    const bobHistory = bob.socket.direct.find((row) => row.event === 'chatHistory');
    expect(bobHistory.payload.messages.map((row) => row.text)).toEqual([
      'Already posted',
      'Planners still post',
    ]);

    const httpGuest = await request(app)
      .get('/api/plans/plan-1/chat')
      .set('Authorization', `Bearer ${sign('gus')}`);
    expect(httpGuest.status).toBe(403);
    expect(httpGuest.body.message).toBe('Chat is not available.');

    const httpOwner = await request(app)
      .get('/api/plans/plan-1/chat')
      .set('Authorization', `Bearer ${sign('alice')}`);
    expect(httpOwner.status).toBe(200);
    expect(httpOwner.body.messages.map((row) => row.text)).toEqual([
      'Already posted',
      'Planners still post',
    ]);

    const httpCollaborator = await request(app)
      .get('/api/plans/plan-1/chat')
      .set('Authorization', `Bearer ${sign('bob')}`);
    expect(httpCollaborator.status).toBe(200);
    expect(httpCollaborator.body.messages).toHaveLength(2);
  });
});
