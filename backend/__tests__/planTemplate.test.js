jest.mock('../utils/notifications', () => ({
  notifyUsers: jest.fn().mockResolvedValue(undefined),
}));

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
const Attachment = require('../models/Attachment');
const ActivityRevision = require('../models/ActivityRevision');
const SupportLog = require('../models/SupportLog');
const Template = require('../models/Template');
const { Event } = require('../models/Event');
const { notifyUsers } = require('../utils/notifications');
const { upgradeBody } = require('../utils/membershipTiers');
const { ARCHIVED_MESSAGE } = require('../utils/planArchive');
const { storageKeyFor, absolutePath } = require('../utils/attachmentStore');

jest.setTimeout(30000);

const DAY_MS = 24 * 60 * 60 * 1000;
const JPEG = Buffer.from([
  0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01,
  0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xff, 0xd9,
]);
const PDF = Buffer.from('%PDF-1.1\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n');

let mongo;
let uploadDir;
const previousUpload = process.env.UPLOAD_DIR;

function bearer(token) {
  return { Authorization: `Bearer ${token}` };
}

function iso(value) {
  if (!value) return null;
  return new Date(value).toISOString();
}

function utcDay(value) {
  const date = new Date(value);
  return Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate());
}

async function registerAndLogin(email, firstName) {
  await allowRegister(email);
  const registerRes = await request(app)
    .post('/api/auth/register')
    .send({
      firstName,
      lastName: 'Lovelace',
      email,
      password: 'password1',
      termsAccepted: true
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
  };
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

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
  uploadDir = await fs.mkdtemp(path.join(os.tmpdir(), 'plan-template-'));
  process.env.UPLOAD_DIR = uploadDir;
});

afterEach(async () => {
  await Promise.all([
    User.deleteMany({}),
    Plan.deleteMany({}),
    PlanUser.deleteMany({}),
    Invitation.deleteMany({}),
    Event.deleteMany({}),
    Attachment.deleteMany({}),
    ActivityRevision.deleteMany({}),
    SupportLog.deleteMany({}),
    Template.deleteMany({}),
  ]);
});

afterAll(async () => {
  await mongoose.disconnect();
  await mongo.stop();
  if (previousUpload == null) delete process.env.UPLOAD_DIR;
  else process.env.UPLOAD_DIR = previousUpload;
  if (uploadDir) await fs.rm(uploadDir, { recursive: true, force: true });
});

describe('plan templates', () => {
  test('saving a library template leaves the plan alone, and creating from it shifts the dates', async () => {
    const open = await request(app).get('/api/templates');
    expect(open.status).toBe(401);

    const ada = await registerAndLogin('ada-template@example.com', 'Ada');
    const grace = await registerAndLogin('grace-template@example.com', 'Grace');
    const alan = await registerAndLogin('alan-template@example.com', 'Alan');
    const created = await request(app)
      .post('/api/plans')
      .set(bearer(ada.token))
      .send({
        type: 'trip',
        name: 'Paris week',
        destination: 'Paris',
        timeZone: 'UTC',
        startDate: '2026-10-27T00:00:00.000Z',
        endDate: '2026-10-30T00:00:00.000Z',
      });
    expect(created.status).toBe(201);
    const planId = created.body.plan._id;

    const flight = await request(app)
      .post('/api/activities')
      .set(bearer(ada.token))
      .send({
        name: 'DL 961',
        type: 'flight',
        planId,
        googlePlaceId: 'ChIJ-cdg',
        location: 'CDG',
        cost: 480,
        costType: 'actual',
        details: 'Overnight',
        bookingReference: 'ABC123',
        urlLinks: [{ linkName: 'Check in', linkUrl: 'https://example.com/check-in' }],
        startTimeZone: 'America/New_York',
        endTimeZone: 'Europe/Paris',
        legs: [
          {
            origin: 'ATL',
            originTimeZone: 'America/New_York',
            destination: 'CDG',
            destinationTimeZone: 'Europe/Paris',
            departure: '2026-10-28T12:00:00.000Z',
            arrival: '2026-10-28T22:00:00.000Z',
            durationMinutes: 600,
          },
        ],
      });
    expect(flight.status).toBe(201);
    const dinner = await request(app)
      .post('/api/activities')
      .set(bearer(ada.token))
      .send({
        name: 'Dinner',
        type: 'dining',
        planId,
        location: 'Le Cafe',
        googlePlaceId: 'ChIJ-cafe',
        cost: 80,
        startTime: '2026-10-29T19:00:00.000Z',
        endTime: '2026-10-29T21:00:00.000Z',
        startTimeZone: 'Europe/Paris',
        endTimeZone: 'Europe/Paris',
      });
    expect(dinner.status).toBe(201);

    const edited = await request(app)
      .put(`/api/plans/${planId}`)
      .set(bearer(ada.token))
      .send({
        budget: 250,
        timeZone: 'Europe/Paris',
        hiddenFields: ['budget'],
      });
    expect(edited.status).toBe(200);
    await Plan.updateOne(
      { _id: planId },
      {
        $set: {
          planningState: 'reviewing',
          location: 'Left Bank',
          sourcePlanId: 'other-plan',
          linkedActivityIds: ['foreign-activity'],
          titleImage: JPEG,
          titleImageType: 'image/jpeg',
        },
      },
    );
    await Event.create({
      _id: 'foreign-activity',
      name: 'Stay home',
      type: 'tour',
      planId: 'other-plan',
      ownerId: grace.userId,
      cost: 10,
      startTime: new Date('2026-10-28T08:00:00.000Z'),
    });
    const ticketId = 'ticket-file';
    const ticketKey = storageKeyFor(ticketId);
    await fs.mkdir(path.dirname(absolutePath(ticketKey)), { recursive: true });
    await fs.writeFile(absolutePath(ticketKey), PDF);
    await Attachment.create({
      _id: ticketId,
      activityId: flight.body._id,
      planId,
      uploadedBy: ada.userId,
      filename: 'ticket.pdf',
      mimeType: 'application/pdf',
      size: PDF.length,
      storageKey: ticketKey,
    });
    await acceptRole(ada.token, grace.token, planId, 'grace-template@example.com', 'Collaborator');
    await acceptRole(ada.token, alan.token, planId, 'alan-template@example.com', 'Guest');

    const beforePlan = await Plan.findById(planId).lean();
    const beforeActivities = await Event.find({ planId }).sort({ name: 1 }).lean();
    expect(beforeActivities).toHaveLength(2);

    const reviewDenied = await request(app)
      .get(`/api/plans/${planId}/save-as-template`)
      .set(bearer(grace.token));
    expect(reviewDenied.status).toBe(403);

    const review = await request(app)
      .get(`/api/plans/${planId}/save-as-template`)
      .set(bearer(ada.token));
    expect(review.status).toBe(200);
    expect(review.body.hasTitleImage).toBe(true);
    expect(review.body.existingTemplate).toBeNull();
    expect(review.body.links).toEqual([
      expect.objectContaining({
        id: `${flight.body._id}:0`,
        linkUrl: 'https://example.com/check-in',
      }),
    ]);
    expect(review.body.attachments).toEqual([
      expect.objectContaining({ id: ticketId, filename: 'ticket.pdf' }),
    ]);

    const collaborator = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(grace.token))
      .send({ name: 'Week template', description: 'A week in Paris' });
    expect(collaborator.status).toBe(403);
    expect(collaborator.body).toEqual({
      message: 'Only the Owner can save a plan as a template.',
    });
    const guest = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(alan.token))
      .send({ name: 'Week template', description: 'A week in Paris' });
    expect(guest.status).toBe(403);
    const badName = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(ada.token))
      .send({ name: 4, description: 'A week in Paris' });
    expect(badName.status).toBe(400);
    expect(badName.body).toEqual({ message: 'Name must be text.' });
    const missingNote = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(ada.token))
      .send({ name: 'Week template' });
    expect(missingNote.status).toBe(400);
    expect(missingNote.body).toEqual({ message: 'Description is required.' });
    const longNote = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(ada.token))
      .send({ name: 'Week template', description: 'x'.repeat(501) });
    expect(longNote.status).toBe(400);
    expect(longNote.body).toEqual({ message: 'Description is too long.' });
    expect(await Template.countDocuments()).toBe(0);

    const callsBefore = notifyUsers.mock.calls.length;
    const saved = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(ada.token))
      .send({ name: '  Week template  ', description: '  A week in Paris  ' });
    expect(saved.status).toBe(201);
    expect(notifyUsers.mock.calls.length).toBe(callsBefore);
    const template = saved.body.template;
    expect(template._id).toBeTruthy();
    expect(template._id).not.toBe(planId);
    expect(template.name).toBe('Week template');
    expect(template.description).toBe('A week in Paris');
    expect(template.ownerId).toBe(ada.userId);
    expect(template.ownerName).toBe('Ada Lovelace');
    expect(template.sourcePlanId).toBe(planId);
    expect(template.price).toBe(0);
    expect(template.activities).toBeUndefined();
    const stored = await Template.findById(template._id).lean();
    expect(stored.budget).toBe(0);
    expect(stored.startDate).toBeFalsy();
    expect(stored.endDate).toBeFalsy();
    expect(stored.keepHeaderImage).toBe(false);
    expect(stored.attachments).toEqual([]);
    expect(stored.activities).toHaveLength(2);
    for (const snap of stored.activities) {
      expect(snap._id).toBeUndefined();
      expect(snap.planId).toBeUndefined();
      expect(snap.ownerId).toBeUndefined();
      expect(snap.cost).toBe(0);
      expect(snap.urlLinks || []).toEqual([]);
    }
    const snapFlight = stored.activities.find((row) => row.name === 'DL 961');
    const snapDinner = stored.activities.find((row) => row.name === 'Dinner');
    expect(snapFlight.googlePlaceId).toBe('ChIJ-cdg');
    expect(snapFlight.location).toBe('CDG');
    expect(snapFlight.details).toBe('Overnight');
    expect(snapFlight.legs[0].origin).toBe('ATL');
    expect(snapFlight.startOffsetMs).toBe(
      new Date(snapFlight.startTime).getTime() - new Date(snapFlight.startTime).getTime(),
    );
    expect(snapDinner.startOffsetMs).toBe(
      new Date(beforeActivities.find((row) => row.name === 'Dinner').startTime).getTime()
        - new Date(beforeActivities.find((row) => row.name === 'DL 961').startTime
          || beforeActivities.find((row) => row.name === 'DL 961').legs[0].departure).getTime(),
    );
    expect(await Plan.findById(template._id)).toBeNull();

    const afterPlan = await Plan.findById(planId).lean();
    const afterActivities = await Event.find({ planId }).sort({ name: 1 }).lean();
    expect(afterPlan.name).toBe(beforePlan.name);
    expect(afterPlan.updatedAt).toEqual(beforePlan.updatedAt);
    expect(afterActivities.map((row) => row._id)).toEqual(beforeActivities.map((row) => row._id));
    expect(await Attachment.countDocuments({ planId })).toBe(1);

    const listedPlans = await request(app).get('/api/plans').set(bearer(ada.token));
    expect(listedPlans.body.plans.map((row) => row.name)).toEqual(['Paris week']);
    const listed = await request(app).get('/api/templates').set(bearer(ada.token));
    expect(listed.status).toBe(200);
    expect(listed.body.templates.map((row) => row.name)).toEqual(['Week template']);
    expect(listed.body.templates[0].description).toBe('A week in Paris');
    expect(listed.body.templates[0].ownerName).toBe('Ada Lovelace');
    expect(listed.body.templates[0].price).toBe(0);
    expect(listed.body.templates[0].activities).toBeUndefined();
    const graceList = await request(app).get('/api/templates').set(bearer(grace.token));
    expect(graceList.body.templates.map((row) => row.name)).toEqual(['Week template']);
    const searched = await request(app)
      .get('/api/templates')
      .query({ q: 'paris' })
      .set(bearer(grace.token));
    expect(searched.body.templates.map((row) => row.name)).toEqual(['Week template']);
    const missed = await request(app)
      .get('/api/templates')
      .query({ q: 'tokyo' })
      .set(bearer(grace.token));
    expect(missed.body.templates).toEqual([]);

    const again = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(ada.token))
      .send({ name: 'Week template', description: 'Updated week' });
    expect(again.status).toBe(409);
    const overwritten = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(ada.token))
      .send({
        name: 'Week template',
        description: 'Updated week in Paris',
        overwrite: true,
        keepHeaderImage: true,
        keepLinkIds: [`${flight.body._id}:0`],
        keepAttachmentIds: [ticketId],
      });
    expect(overwritten.status).toBe(200);
    expect(await Template.countDocuments({ ownerId: ada.userId })).toBe(1);
    const updated = await Template.findById(template._id).select('+titleImage').lean();
    expect(updated.description).toBe('Updated week in Paris');
    expect(updated.keepHeaderImage).toBe(true);
    expect(updated.attachments).toHaveLength(1);
    expect(updated.activities.find((row) => row.name === 'DL 961').urlLinks).toEqual([
      expect.objectContaining({ linkUrl: 'https://example.com/check-in' }),
    ]);

    const credits = await request(app)
      .get('/api/users/me/ai-credits')
      .set(bearer(ada.token));
    expect(credits.body.plansOwned).toBe(1);

    const missingDate = await request(app)
      .post(`/api/templates/${template._id}/create-plan`)
      .set(bearer(grace.token))
      .send({ name: 'November week' });
    expect(missingDate.status).toBe(400);
    expect(missingDate.body).toEqual({ message: 'Start date is required.' });

    const madeCalls = notifyUsers.mock.calls.length;
    const made = await request(app)
      .post(`/api/templates/${template._id}/create-plan`)
      .set(bearer(grace.token))
      .send({
        name: '  November week  ',
        startDate: '2026-11-04',
        timeZone: 'UTC',
        destination: 'Paris',
      });
    expect(made.status).toBe(201);
    expect(notifyUsers.mock.calls.length).toBe(madeCalls);
    const plan = made.body.plan;
    expect(plan._id).not.toBe(planId);
    expect(plan._id).not.toBe(template._id);
    expect(plan.name).toBe('November week');
    expect(plan.ownerId).toBe(grace.userId);
    expect(plan.destination).toBe('Paris');
    expect(plan.budget).toBe(0);
    expect(plan.timeZone).toBe('UTC');
    expect(plan.sourcePlanId || '').toBe('');
    expect(plan.linkedActivityIds || []).toEqual([]);
    expect(plan.status).toBe('active');

    const copies = await Event.find({ planId: plan._id }).lean();
    expect(copies).toHaveLength(2);
    const flightCopy = copies.find((row) => row.name === 'DL 961');
    const dinnerCopy = copies.find((row) => row.name === 'Dinner');
    const sourceFlight = beforeActivities.find((row) => row.name === 'DL 961');
    const sourceDinner = beforeActivities.find((row) => row.name === 'Dinner');
    expect(flightCopy._id).not.toBe(sourceFlight._id);
    expect(flightCopy.planId).toBe(plan._id);
    expect(flightCopy.ownerId).toBe(grace.userId);
    expect(flightCopy.cost).toBe(0);
    expect(flightCopy.urlLinks).toEqual([
      expect.objectContaining({ linkUrl: 'https://example.com/check-in' }),
    ]);
    expect(utcDay(flightCopy.startTime || flightCopy.legs[0].departure)).toBe(Date.UTC(2026, 10, 4));
    expect(utcDay(dinnerCopy.startTime) - utcDay(flightCopy.startTime || flightCopy.legs[0].departure))
      .toBe(utcDay(sourceDinner.startTime) - utcDay(sourceFlight.startTime || sourceFlight.legs[0].departure));
    expect(dinnerCopy.cost).toBe(0);
    expect(await PlanUser.find({ planId: plan._id }).lean()).toEqual([
      expect.objectContaining({ userId: grace.userId, role: 'Owner' }),
    ]);
    expect(await Invitation.countDocuments({ planId: plan._id })).toBe(0);
    expect(await Attachment.countDocuments({ planId: plan._id })).toBe(1);
    expect(await ActivityRevision.countDocuments({ planId: plan._id })).toBe(0);
    const copiedPlan = await Plan.findById(plan._id).select('+titleImage').lean();
    expect(copiedPlan.titleImage).toBeTruthy();
    expect(await Event.find({ planId }).sort({ name: 1 }).lean()).toMatchObject(
      beforeActivities.map((row) => ({ _id: row._id, name: row.name })),
    );
    expect((await Template.findById(template._id).lean()).description).toBe('Updated week in Paris');

    const owned = await request(app)
      .get('/api/users/me/ai-credits')
      .set(bearer(grace.token));
    expect(owned.body.plansOwned).toBe(1);
    const names = await request(app).get('/api/plans').set(bearer(grace.token));
    expect(names.body.plans.map((row) => row.name).sort()).toEqual([
      'November week',
      'Paris week',
    ]);
    expect(names.body.plans.map((row) => row._id)).not.toContain(template._id);
    const adaNames = await request(app).get('/api/plans').set(bearer(ada.token));
    expect(adaNames.body.plans.map((row) => row.name)).toEqual(['Paris week']);

    const adaCopy = await request(app)
      .post(`/api/templates/${template._id}/create-plan`)
      .set(bearer(ada.token))
      .send({ name: 'Ada copy', startDate: '2026-12-01' });
    expect(adaCopy.status).toBe(201);
    const capped = await request(app)
      .post(`/api/templates/${template._id}/create-plan`)
      .set(bearer(ada.token))
      .send({ name: 'One more', startDate: '2026-12-08' });
    expect(capped.status).toBe(402);
    expect(capped.body).toEqual(upgradeBody('trial'));
    expect(await Plan.countDocuments({ ownerId: ada.userId })).toBe(2);
    expect(await Template.countDocuments({ ownerId: ada.userId })).toBe(1);

    const archived = await request(app)
      .post(`/api/plans/${planId}/archive`)
      .set(bearer(ada.token))
      .send({ description: 'Done' });
    expect(archived.status).toBe(200);
    const archivedSave = await request(app)
      .post(`/api/plans/${planId}/save-as-template`)
      .set(bearer(ada.token))
      .send({ name: 'Again', description: 'Again' });
    expect(archivedSave.status).toBe(403);
    expect(archivedSave.body).toEqual({ message: ARCHIVED_MESSAGE });
    expect(await Template.countDocuments({ ownerId: ada.userId })).toBe(1);
  });
});
