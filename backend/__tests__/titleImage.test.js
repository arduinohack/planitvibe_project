const fs = require('fs/promises');
const os = require('os');
const path = require('path');
const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const User = require('../models/User');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const Invitation = require('../models/Invitation');

jest.setTimeout(30000);

const MAX_BYTES = 2 * 1024 * 1024;
const JPEG = Buffer.from([
  0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01,
  0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xff, 0xd9,
]);
const JPEG_NEXT = Buffer.from([
  0xff, 0xd8, 0xff, 0xe1, 0x00, 0x08, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00, 0xff, 0xd9,
]);
const PNG = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

let mongo;
let uploadDir;
let previousUpload;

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
  return { token: loginRes.body.token, userId: loginRes.body.user._id, email };
}

function bearer(token) {
  return { Authorization: `Bearer ${token}` };
}

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set(bearer(token))
    .send({ type: 'trip', name: 'Paris', destination: 'Paris', timeZone: 'UTC' });
  expect(res.status).toBe(201);
  expect(res.body.plan.titleImage).toBeUndefined();
  expect(res.body.plan.titleImageType).toBeUndefined();
  return res.body.plan._id;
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

function upload(token, planId, buffer, filename, contentType) {
  return request(app)
    .post(`/api/plans/${planId}/title-image`)
    .set(bearer(token))
    .attach('file', buffer, { filename, contentType });
}

function useStencil(token, planId) {
  return request(app)
    .post(`/api/plans/${planId}/title-image`)
    .set(bearer(token))
    .send({ useStencil: true });
}

function getImage(token, planId) {
  const req = request(app)
    .get(`/api/plans/${planId}/title-image`)
    .buffer(true)
    .parse((res, callback) => {
      const chunks = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () => callback(null, Buffer.concat(chunks)));
    });
  if (token) req.set(bearer(token));
  return req;
}

function storedBytes(value) {
  if (Buffer.isBuffer(value)) return value;
  if (value instanceof Uint8Array) return Buffer.from(value);
  if (value && typeof value.value === 'function') return Buffer.from(value.value(true));
  if (value && value.buffer) return Buffer.from(value.buffer);
  return Buffer.alloc(0);
}

beforeAll(async () => {
  previousUpload = process.env.UPLOAD_DIR;
  uploadDir = await fs.mkdtemp(path.join(os.tmpdir(), 'wv-title-'));
  process.env.UPLOAD_DIR = uploadDir;
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

afterEach(async () => {
  await Promise.all([
    User.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    Invitation.deleteMany({}),
  ]);
  const names = await fs.readdir(uploadDir);
  await Promise.all(names.map((name) => fs.rm(path.join(uploadDir, name), { recursive: true, force: true })));
});

afterAll(async () => {
  if (previousUpload == null) delete process.env.UPLOAD_DIR;
  else process.env.UPLOAD_DIR = previousUpload;
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
  await fs.rm(uploadDir, { recursive: true, force: true });
});

describe('plan title image', () => {
  test('an owner can upload a JPEG and a member can read it', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada', lastName: 'Lovelace', email: 'ada-title@example.com',
    });
    const gus = await registerAndLogin({
      firstName: 'Gus', lastName: 'Guest', email: 'gus-title@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, gus.token, planId, gus.email, 'Guest');

    const missing = await getImage(ada.token, planId);
    expect(missing.status).toBe(404);

    const created = await upload(ada.token, planId, JPEG, 'banner.jpg', 'image/jpeg');
    expect(created.status).toBe(200);
    expect(created.body).toEqual({ hasTitleImage: true });

    const stored = await Plan.findById(planId).select('+titleImage +titleImageType').lean();
    expect(storedBytes(stored.titleImage).equals(JPEG)).toBe(true);
    expect(stored.titleImageType).toBe('image/jpeg');
    expect(await fs.readdir(uploadDir)).toEqual([]);

    const file = await getImage(gus.token, planId);
    expect(file.status).toBe(200);
    expect(file.headers['content-type']).toMatch(/^image\/jpeg/);
    expect(file.headers['cache-control']).toBe('private, max-age=3600');
    expect(file.body.equals(JPEG)).toBe(true);

    const detail = await request(app).get(`/api/plans/${planId}`).set(bearer(ada.token));
    expect(detail.status).toBe(200);
    expect(detail.body.plan.titleImage).toBeUndefined();
    expect(detail.body.plan.titleImageType).toBeUndefined();
    const listed = await request(app).get('/api/plans').set(bearer(ada.token));
    const row = listed.body.plans.find((plan) => plan._id === planId);
    expect(row.titleImage).toBeUndefined();
    expect(row.titleImageType).toBeUndefined();

    const replaced = await upload(ada.token, planId, JPEG_NEXT, 'next.jpeg', 'application/octet-stream');
    expect(replaced.status).toBe(200);
    const again = await getImage(ada.token, planId);
    expect(again.body.equals(JPEG_NEXT)).toBe(true);
  });

  test('a collaborator can apply their stencil and remove the title image', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada', lastName: 'Lovelace', email: 'ada-copy@example.com',
    });
    const bea = await registerAndLogin({
      firstName: 'Bea', lastName: 'Planner', email: 'bea-copy@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, bea.token, planId, bea.email, 'Collaborator');

    const missingStencil = await useStencil(bea.token, planId);
    expect(missingStencil.status).toBe(400);
    expect(missingStencil.body.message).toBe('No header stencil');

    await User.updateOne(
      { _id: bea.userId },
      { $set: { stencilImage: JPEG, stencilImageType: 'image/jpeg' } },
    );
    const applied = await useStencil(bea.token, planId);
    expect(applied.status).toBe(200);
    expect(applied.body).toEqual({ hasTitleImage: true });
    const file = await getImage(ada.token, planId);
    expect(file.status).toBe(200);
    expect(file.body.equals(JPEG)).toBe(true);

    const stencil = await User.findById(bea.userId).select('+stencilImage').lean();
    expect(storedBytes(stencil.stencilImage).equals(JPEG)).toBe(true);

    const removed = await request(app)
      .delete(`/api/plans/${planId}/title-image`)
      .set(bearer(bea.token));
    expect(removed.status).toBe(204);
    const stored = await Plan.findById(planId).select('+titleImage').lean();
    expect(stored.titleImage == null).toBe(true);
    expect((await getImage(ada.token, planId)).status).toBe(404);
  });

  test('a guest and a non-member cannot change the title image', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada', lastName: 'Lovelace', email: 'ada-role@example.com',
    });
    const gus = await registerAndLogin({
      firstName: 'Gus', lastName: 'Guest', email: 'gus-role@example.com',
    });
    const eve = await registerAndLogin({
      firstName: 'Eve', lastName: 'Outsider', email: 'eve-role@example.com',
    });
    const planId = await createPlan(ada.token);
    await acceptRole(ada.token, gus.token, planId, gus.email, 'Guest');
    expect((await upload(ada.token, planId, JPEG, 'banner.jpg', 'image/jpeg')).status).toBe(200);

    const guestPost = await upload(gus.token, planId, JPEG_NEXT, 'other.jpg', 'image/jpeg');
    expect(guestPost.status).toBe(403);
    const guestStencil = await useStencil(gus.token, planId);
    expect(guestStencil.status).toBe(403);
    const guestDelete = await request(app)
      .delete(`/api/plans/${planId}/title-image`)
      .set(bearer(gus.token));
    expect(guestDelete.status).toBe(403);

    expect((await upload(eve.token, planId, JPEG_NEXT, 'other.jpg', 'image/jpeg')).status).toBe(403);
    expect((await getImage(eve.token, planId)).status).toBe(403);
    expect((await request(app).delete(`/api/plans/${planId}/title-image`).set(bearer(eve.token))).status).toBe(403);

    const kept = await getImage(gus.token, planId);
    expect(kept.status).toBe(200);
    expect(kept.body.equals(JPEG)).toBe(true);
  });

  test('rejects a missing token, a non-JPEG, and a file over 2 MB', async () => {
    const ada = await registerAndLogin({
      firstName: 'Ada', lastName: 'Lovelace', email: 'ada-limit@example.com',
    });
    const planId = await createPlan(ada.token);
    const path = `/api/plans/${planId}/title-image`;

    expect((await request(app).post(path)).status).toBe(401);
    expect((await request(app).get(path)).status).toBe(401);
    expect((await request(app).delete(path)).status).toBe(401);

    const png = await upload(ada.token, planId, PNG, 'banner.jpg', 'image/jpeg');
    expect(png.status).toBe(400);
    expect(png.body.message).toBe('Only JPEG images can be uploaded');

    const text = await upload(ada.token, planId, Buffer.from('not a jpeg'), 'notes.txt', 'text/plain');
    expect(text.status).toBe(400);
    expect(text.body.message).toBe('Only JPEG images can be uploaded');

    const big = Buffer.alloc(MAX_BYTES + 1);
    big[0] = 0xff;
    big[1] = 0xd8;
    big[2] = 0xff;
    const over = await upload(ada.token, planId, big, 'big.jpg', 'image/jpeg');
    expect(over.status).toBe(400);
    expect(over.body.message).toBe('JPEG must be 2 MB or smaller');

    const exact = Buffer.alloc(MAX_BYTES);
    exact[0] = 0xff;
    exact[1] = 0xd8;
    exact[2] = 0xff;
    const fits = await upload(ada.token, planId, exact, 'exact.jpg', 'image/jpeg');
    expect(fits.status).toBe(200);
    const stored = await Plan.findById(planId).select('+titleImage').lean();
    expect(storedBytes(stored.titleImage).length).toBe(MAX_BYTES);
    expect(await fs.readdir(uploadDir)).toEqual([]);
  });
});
