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
const { Event } = require('../models/Event');
const Attachment = require('../models/Attachment');
const { absolutePath } = require('../utils/attachmentStore');
const { ATTACH_MESSAGE } = require('../utils/planAccess');

jest.setTimeout(30000);

const PNG = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  'base64',
);
const PDF = Buffer.from('%PDF-1.1\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n');
const TEXT = Buffer.from('not an image');

let mongo;
let uploadDir;
const previousUpload = process.env.UPLOAD_DIR;

function bearer(token) {
  return { Authorization: `Bearer ${token}` };
}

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
  return { token: loginRes.body.token, userId: loginRes.body.user._id, email };
}

async function createPlan(token) {
  const res = await request(app)
    .post('/api/plans')
    .set(bearer(token))
    .send({
      type: 'trip',
      name: 'Paris trip',
      destination: 'Paris',
      timeZone: 'UTC',
    });
  expect(res.status).toBe(201);
  return res.body.plan._id;
}

async function createActivity(token, planId) {
  const res = await request(app)
    .post('/api/activities')
    .set(bearer(token))
    .send({ planId, name: 'Museum visit', type: 'tour', durationMinutes: 60 });
  expect(res.status).toBe(201);
  return res.body._id;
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

function attachPlan(token, planId, buffer, filename, contentType) {
  return request(app)
    .post(`/api/plans/${planId}/attachments`)
    .set(bearer(token))
    .attach('file', buffer, { filename, contentType });
}

function downloadPlan(token, planId, attachmentId) {
  return request(app)
    .get(`/api/plans/${planId}/attachments/${attachmentId}`)
    .set(bearer(token))
    .buffer(true)
    .parse((res, callback) => {
      const chunks = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () => callback(null, Buffer.concat(chunks)));
    });
}

beforeAll(async () => {
  uploadDir = await fs.mkdtemp(path.join(os.tmpdir(), 'wv-plan-uploads-'));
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
    Event.deleteMany({}),
    Attachment.deleteMany({}),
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

describe('plan attachments', () => {
  test('owner and collaborator can upload, and a guest can list and download', async () => {
    const owner = await registerAndLogin('ada-plan-file@example.com');
    const collaborator = await registerAndLogin('bea-plan-file@example.com');
    const guest = await registerAndLogin('gus-plan-file@example.com');
    const planId = await createPlan(owner.token);
    await acceptRole(owner.token, collaborator.token, planId, collaborator.email, 'Collaborator');
    await acceptRole(owner.token, guest.token, planId, guest.email, 'Guest');

    const missing = await request(app).get(`/api/plans/${planId}/attachments`);
    expect(missing.status).toBe(401);
    expect(missing.body.message).toBe('No token, authorization denied');

    const uploaded = await attachPlan(owner.token, planId, PNG, 'photo.png', 'image/png');
    expect(uploaded.status).toBe(201);
    expect(uploaded.body.storageKey).toBeUndefined();
    expect(uploaded.body.activityId).toBe('');
    expect(uploaded.body.planId).toBe(planId);
    expect(uploaded.body.uploadedBy).toBe(owner.userId);
    expect(uploaded.body.filename).toBe('photo.png');
    expect(uploaded.body.mimeType).toBe('image/png');
    expect(uploaded.body.size).toBe(PNG.length);
    expect(uploaded.body.id).toBeTruthy();

    const stored = await Attachment.findById(uploaded.body.id).select('+storageKey').lean();
    expect(stored.activityId).toBe('');
    expect(stored.storageKey).toMatch(/^[0-9a-f]{2}\/[0-9a-f]{2}\/[0-9a-f-]{36}$/);
    const onDisk = absolutePath(stored.storageKey);
    expect(await fs.readFile(onDisk)).toEqual(PNG);

    const collabPdf = await attachPlan(collaborator.token, planId, PDF, 'ticket.txt', 'text/plain');
    expect(collabPdf.status).toBe(201);
    expect(collabPdf.body.mimeType).toBe('application/pdf');
    expect(collabPdf.body.filename).toBe('ticket.pdf');

    const guestUpload = await attachPlan(guest.token, planId, PNG, 'nope.png', 'image/png');
    expect(guestUpload.status).toBe(403);
    expect(guestUpload.body.message).toBe('Only Owner or Collaborator can add attachments');

    const listed = await request(app)
      .get(`/api/plans/${planId}/attachments`)
      .set(bearer(guest.token));
    expect(listed.status).toBe(200);
    expect(listed.body.map((row) => row.id).sort()).toEqual(
      [uploaded.body.id, collabPdf.body.id].sort(),
    );
    expect(listed.body.every((row) => row.storageKey == null)).toBe(true);
    expect(listed.body.every((row) => row.activityId === '')).toBe(true);

    const file = await downloadPlan(guest.token, planId, uploaded.body.id);
    expect(file.status).toBe(200);
    expect(file.headers['content-type']).toMatch(/^image\/png/);
    expect(file.headers['content-disposition']).toContain('photo.png');
    expect(file.headers['x-content-type-options']).toBe('nosniff');
    expect(Buffer.isBuffer(file.body)).toBe(true);
    expect(file.body.equals(PNG)).toBe(true);
  });

  test('owner or collaborator can delete, and a guest cannot', async () => {
    const owner = await registerAndLogin('ada-plan-del@example.com');
    const collaborator = await registerAndLogin('bea-plan-del@example.com');
    const other = await registerAndLogin('cam-plan-del@example.com');
    const guest = await registerAndLogin('gus-plan-del@example.com');
    const stranger = await registerAndLogin('dee-plan-del@example.com');
    const planId = await createPlan(owner.token);
    await acceptRole(owner.token, collaborator.token, planId, collaborator.email, 'Collaborator');
    await acceptRole(owner.token, other.token, planId, other.email, 'Collaborator');
    await acceptRole(owner.token, guest.token, planId, guest.email, 'Guest');

    const uploaded = await attachPlan(
      collaborator.token,
      planId,
      PNG,
      'shared.png',
      'image/png',
    );
    expect(uploaded.status).toBe(201);
    const stored = await Attachment.findById(uploaded.body.id).select('+storageKey').lean();
    const onDisk = absolutePath(stored.storageKey);

    const strangerList = await request(app)
      .get(`/api/plans/${planId}/attachments`)
      .set(bearer(stranger.token));
    expect(strangerList.status).toBe(403);
    expect(strangerList.body.message).toBe('Only plan members can view attachments');

    const strangerFile = await request(app)
      .get(`/api/plans/${planId}/attachments/${uploaded.body.id}`)
      .set(bearer(stranger.token));
    expect(strangerFile.status).toBe(403);

    const guestDelete = await request(app)
      .delete(`/api/plans/${planId}/attachments/${uploaded.body.id}`)
      .set(bearer(guest.token));
    expect(guestDelete.status).toBe(403);
    expect(guestDelete.body.message).toBe('Only Owner or Collaborator can delete attachments');
    expect(await fs.readFile(onDisk)).toEqual(PNG);

    const removed = await request(app)
      .delete(`/api/plans/${planId}/attachments/${uploaded.body.id}`)
      .set(bearer(other.token));
    expect(removed.status).toBe(200);
    expect(removed.body).toEqual({ id: uploaded.body.id, deleted: true });
    expect(await Attachment.findById(uploaded.body.id)).toBeNull();
    await expect(fs.access(onDisk)).rejects.toThrow();

    const gone = await request(app)
      .get(`/api/plans/${planId}/attachments/${uploaded.body.id}`)
      .set(bearer(owner.token));
    expect(gone.status).toBe(404);
    expect(gone.body.message).toBe('Attachment not found');
  });

  test('rejects other file types, files over 10 MB, and a sixth attachment', async () => {
    const owner = await registerAndLogin('ada-plan-limit@example.com');
    const planId = await createPlan(owner.token);

    const text = await attachPlan(owner.token, planId, TEXT, 'notes.txt', 'text/plain');
    expect(text.status).toBe(400);
    expect(text.body.message).toBe('Only images and PDF files can be attached');
    expect(await Attachment.countDocuments({ planId, activityId: '' })).toBe(0);

    const spoofed = await attachPlan(
      owner.token,
      planId,
      Buffer.from('MZ not a png'),
      'photo.png',
      'image/png',
    );
    expect(spoofed.status).toBe(400);
    expect(spoofed.body.message).toBe('Only images and PDF files can be attached');

    const big = Buffer.alloc(10 * 1024 * 1024 + 1, 1);
    const oversized = await attachPlan(owner.token, planId, big, 'huge.png', 'image/png');
    expect(oversized.status).toBe(400);
    expect(oversized.body.message).toBe('File must be 10 MB or smaller');

    for (let index = 0; index < 5; index += 1) {
      const saved = await attachPlan(owner.token, planId, PNG, `photo-${index}.png`, 'image/png');
      expect(saved.status).toBe(201);
    }
    const sixth = await attachPlan(owner.token, planId, PNG, 'photo-5.png', 'image/png');
    expect(sixth.status).toBe(400);
    expect(sixth.body.message).toBe('A plan can have at most 5 attachments');
    expect(await Attachment.countDocuments({ planId, activityId: '' })).toBe(5);
  });

  test('plan attachments stay separate from activity attachments', async () => {
    const owner = await registerAndLogin('ada-plan-split@example.com');
    const planId = await createPlan(owner.token);
    const activityId = await createActivity(owner.token, planId);

    const planFile = await attachPlan(owner.token, planId, PNG, 'plan.png', 'image/png');
    expect(planFile.status).toBe(201);

    const activityFile = await request(app)
      .post(`/api/activities/${activityId}/attachments`)
      .set(bearer(owner.token))
      .attach('file', PDF, { filename: 'activity.pdf', contentType: 'application/pdf' });
    expect(activityFile.status).toBe(201);

    const planListed = await request(app)
      .get(`/api/plans/${planId}/attachments`)
      .set(bearer(owner.token));
    expect(planListed.status).toBe(200);
    expect(planListed.body.map((row) => row.id)).toEqual([planFile.body.id]);

    const activityListed = await request(app)
      .get(`/api/activities/${activityId}/attachments`)
      .set(bearer(owner.token));
    expect(activityListed.status).toBe(200);
    expect(activityListed.body.map((row) => row.id)).toEqual([activityFile.body.id]);

    const activityViaPlan = await request(app)
      .get(`/api/plans/${planId}/attachments/${activityFile.body.id}`)
      .set(bearer(owner.token));
    expect(activityViaPlan.status).toBe(404);
    expect(activityViaPlan.body.message).toBe('Attachment not found');

    const activityDownload = await request(app)
      .get(`/api/attachments/${activityFile.body.id}/file`)
      .set(bearer(owner.token));
    expect(activityDownload.status).toBe(200);
  });

  test('an expired trial can still attach a plan file', async () => {
    const owner = await registerAndLogin('ada-plan-plus@example.com');
    const planId = await createPlan(owner.token);
    const activityId = await createActivity(owner.token, planId);
    const started = new Date(Date.now() - 15 * 24 * 60 * 60 * 1000);
    const ended = new Date(Date.now() - 60 * 60 * 1000);
    await User.updateOne(
      { _id: owner.userId },
      { $set: { plusActive: false, trialStartedAt: started, trialEndsAt: ended } },
    );
    const activityBlocked = await request(app)
      .post(`/api/activities/${activityId}/attachments`)
      .set(bearer(owner.token))
      .attach('file', PNG, { filename: 'activity.png', contentType: 'image/png' });
    expect(activityBlocked.status).toBe(402);
    expect(activityBlocked.body.message).toBe(ATTACH_MESSAGE);

    const uploaded = await attachPlan(owner.token, planId, PNG, 'plan.png', 'image/png');
    expect(uploaded.status).toBe(201);
    expect(uploaded.body.planId).toBe(planId);
  });

  test('unknown plan and a missing file are 404', async () => {
    const owner = await registerAndLogin('ada-plan-miss@example.com');
    const missingPlan = await attachPlan(owner.token, 'missing-plan', PNG, 'photo.png', 'image/png');
    expect(missingPlan.status).toBe(404);
    expect(missingPlan.body.message).toBe('Plan not found');

    const planId = await createPlan(owner.token);
    const empty = await request(app)
      .get(`/api/plans/${planId}/attachments`)
      .set(bearer(owner.token));
    expect(empty.status).toBe(200);
    expect(empty.body).toEqual([]);

    const noFile = await request(app)
      .get(`/api/plans/${planId}/attachments/missing-file`)
      .set(bearer(owner.token));
    expect(noFile.status).toBe(404);
    expect(noFile.body.message).toBe('Attachment not found');
  });
});
