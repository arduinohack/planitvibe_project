const fs = require('fs/promises');
const os = require('os');
const path = require('path');
const request = require('supertest');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const app = require('../app');
const { allowRegister, clearRegisterInvite } = require('./inviteForRegister');
const User = require('../models/User');

jest.setTimeout(30000);

const STENCIL = '/api/users/me/stencil';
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
    email,
  };
}

function bearer(token) {
  return { Authorization: `Bearer ${token}` };
}

function upload(token, buffer, filename, contentType) {
  return request(app)
    .post(STENCIL)
    .set(bearer(token))
    .attach('file', buffer, { filename, contentType });
}

function storedBytes(value) {
  if (Buffer.isBuffer(value)) return value;
  if (value instanceof Uint8Array) return Buffer.from(value);
  if (value && typeof value.value === 'function') return Buffer.from(value.value(true));
  if (value && value.buffer) return Buffer.from(value.buffer);
  return Buffer.alloc(0);
}

function getStencil(token) {
  const req = request(app)
    .get(STENCIL)
    .buffer(true)
    .parse((res, callback) => {
      const chunks = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () => callback(null, Buffer.concat(chunks)));
    });
  if (token) req.set(bearer(token));
  return req;
}

beforeAll(async () => {
  previousUpload = process.env.UPLOAD_DIR;
  uploadDir = await fs.mkdtemp(path.join(os.tmpdir(), 'wv-stencil-'));
  process.env.UPLOAD_DIR = uploadDir;
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

afterEach(async () => {
  await User.deleteMany({});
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

describe('user stencil image', () => {
  test('a logged-in user can upload a JPEG, replace it, and read it back', async () => {
    const ada = await registerAndLogin('ada-stencil@example.com');

    const missing = await getStencil(ada.token);
    expect(missing.status).toBe(404);
    expect(missing.body.toString()).toContain('Stencil not found');

    const created = await upload(ada.token, JPEG, 'header.jpg', 'image/jpeg');
    expect(created.status).toBe(200);
    expect(created.body).toEqual({ hasStencil: true });

    const stored = await User.findById(ada.userId).select('+stencilImage stencilImageType').lean();
    expect(storedBytes(stored.stencilImage).equals(JPEG)).toBe(true);
    expect(stored.stencilImageType).toBe('image/jpeg');
    expect(await fs.readdir(uploadDir)).toEqual([]);

    const file = await getStencil(ada.token);
    expect(file.status).toBe(200);
    expect(file.headers['content-type']).toMatch(/^image\/jpeg/);
    expect(file.headers['cache-control']).toBe('private, max-age=3600');
    expect(Buffer.isBuffer(file.body)).toBe(true);
    expect(file.body.equals(JPEG)).toBe(true);

    const replaced = await upload(ada.token, JPEG_NEXT, 'next.jpeg', 'application/octet-stream');
    expect(replaced.status).toBe(200);
    expect(replaced.body).toEqual({ hasStencil: true });
    const again = await getStencil(ada.token);
    expect(again.status).toBe(200);
    expect(again.body.equals(JPEG_NEXT)).toBe(true);
    expect(await fs.readdir(uploadDir)).toEqual([]);

    const login = await request(app)
      .post('/api/auth/login')
      .send({ email: ada.email, password: 'password1' });
    expect(login.status).toBe(200);
    expect(login.body.user.stencilImage).toBeUndefined();
    expect(JSON.stringify(login.body.user)).not.toContain(JPEG_NEXT.toString('base64'));
  });

  test('another user does not receive this stencil', async () => {
    const ada = await registerAndLogin('ada-own@example.com');
    const bea = await registerAndLogin('bea-own@example.com');
    const created = await upload(ada.token, JPEG, 'header.jpg', 'image/jpeg');
    expect(created.status).toBe(200);

    const other = await getStencil(bea.token);
    expect(other.status).toBe(404);
  });

  test('delete removes the stencil', async () => {
    const ada = await registerAndLogin('ada-clear@example.com');
    expect((await upload(ada.token, JPEG, 'header.jpg', 'image/jpeg')).status).toBe(200);

    const removed = await request(app).delete(STENCIL).set(bearer(ada.token));
    expect(removed.status).toBe(204);
    expect(removed.text).toBe('');

    const stored = await User.findById(ada.userId).select('+stencilImage').lean();
    expect(stored.stencilImage == null).toBe(true);

    const missing = await getStencil(ada.token);
    expect(missing.status).toBe(404);

    const again = await request(app).delete(STENCIL).set(bearer(ada.token));
    expect(again.status).toBe(204);
  });

  test('rejects a missing token, a non-JPEG, and a file over 2 MB', async () => {
    const ada = await registerAndLogin('ada-limit@example.com');

    const noToken = await request(app).post(STENCIL);
    expect(noToken.status).toBe(401);
    expect((await request(app).get(STENCIL)).status).toBe(401);
    expect((await request(app).delete(STENCIL)).status).toBe(401);

    const png = await upload(ada.token, PNG, 'header.jpg', 'image/jpeg');
    expect(png.status).toBe(400);
    expect(png.body.message).toBe('Only JPEG images can be uploaded');

    const text = await upload(ada.token, Buffer.from('not a jpeg'), 'notes.txt', 'text/plain');
    expect(text.status).toBe(400);
    expect(text.body.message).toBe('Only JPEG images can be uploaded');

    const empty = await upload(ada.token, Buffer.alloc(0), 'empty.jpg', 'image/jpeg');
    expect(empty.status).toBe(400);

    const big = Buffer.alloc(MAX_BYTES + 1);
    big[0] = 0xff;
    big[1] = 0xd8;
    big[2] = 0xff;
    const over = await upload(ada.token, big, 'big.jpg', 'image/jpeg');
    expect(over.status).toBe(400);
    expect(over.body.message).toBe('JPEG must be 2 MB or smaller');

    const exact = Buffer.alloc(MAX_BYTES);
    exact[0] = 0xff;
    exact[1] = 0xd8;
    exact[2] = 0xff;
    const fits = await upload(ada.token, exact, 'exact.jpg', 'image/jpeg');
    expect(fits.status).toBe(200);
    expect(fits.body).toEqual({ hasStencil: true });

    const stored = await User.findById(ada.userId).select('+stencilImage').lean();
    expect(storedBytes(stored.stencilImage).length).toBe(MAX_BYTES);
    expect(await fs.readdir(uploadDir)).toEqual([]);
  });
});
