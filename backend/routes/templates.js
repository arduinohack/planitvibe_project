const express = require('express');
const { v4: uuidv4 } = require('uuid');
const Template = require('../models/Template');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const User = require('../models/User');
const { Event } = require('../models/Event');
const authMiddleware = require('../middleware/auth.js');
const { preparePlanCreate } = require('../utils/planAccess');
const { logSupport } = require('../utils/logSupport');
const {
  readTemplateName,
  readTemplateStart,
  templateFieldsFromPlan,
  shiftedTemplatePlan,
  librarySearchFilter,
  libraryCard,
} = require('../utils/planTemplate');
const {
  copyTemplateFilesToPlan,
  copyTemplateTitleImageToPlan,
} = require('../utils/templateLibrary');
const { creatorTimeFormat } = require('../utils/timeFormat');
const { IANAZone } = require('luxon');

const router = express.Router();

function planGateBody(gate) {
  if (gate && gate.body && typeof gate.body === 'object') return gate.body;
  return { message: gate && gate.message };
}

function callerIdOf(req) {
  return req.user.userId || req.user.id;
}

function readOptionalText(body, key) {
  if (!body || body[key] == null || body[key] === '') return { text: '' };
  if (typeof body[key] !== 'string') return { error: `${key} must be text.` };
  return { text: body[key].trim() };
}

function readCreateOverrides(body) {
  const typeText = readOptionalText(body, 'type');
  if (typeText.error) return typeText;
  if (typeText.text && typeText.text !== 'trip' && typeText.text !== 'plan') {
    return { error: 'Type must be trip or plan.' };
  }
  const zone = readOptionalText(body, 'timeZone');
  if (zone.error) return zone;
  if (zone.text && !IANAZone.isValidZone(zone.text)) {
    return { error: 'Enter a valid time zone.' };
  }
  const destination = readOptionalText(body, 'destination');
  if (destination.error) return destination;
  return {
    type: typeText.text,
    timeZone: zone.text,
    destination: destination.text,
  };
}

async function cardsWithOwners(rows) {
  const missing = rows.filter((row) => !row.creatorName).map((row) => row.ownerId);
  const users = missing.length
    ? await User.find({ _id: { $in: missing } }).select('firstName lastName').lean()
    : [];
  const names = new Map(users.map((user) => {
    const name = [user.firstName, user.lastName].filter(Boolean).join(' ').trim();
    return [String(user._id), name || 'A PlanItVibe member'];
  }));
  return rows.map((row) => libraryCard({
    ...row,
    creatorName: row.creatorName || names.get(String(row.ownerId)) || '',
  }));
}

// GET /api/templates?q=
// Shared library. Templates are not plans and do not count toward the cap.
router.get('/', authMiddleware, async (req, res) => {
  try {
    const templates = await Template.find(librarySearchFilter(req.query && req.query.q))
      .select('-activities -attachments -titleImage -titleImageType')
      .sort({ updatedAt: -1, createdAt: -1 })
      .lean();
    return res.json({ templates: await cardsWithOwners(templates) });
  } catch (err) {
    console.error('List templates error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

// POST /api/templates/:templateId/create-plan { name, startDate, type?, timeZone?, destination? }
// Any signed-in user. The caller becomes the sole Owner of the new plan.
router.post('/:templateId/create-plan', authMiddleware, async (req, res) => {
  const templateId = String(req.params.templateId || '');
  try {
    const callerId = callerIdOf(req);
    const template = await Template.findById(templateId).lean();
    if (!template) return res.status(404).json({ message: 'Template not found' });

    const named = readTemplateName(req.body);
    if (named.error) return res.status(400).json({ message: named.error });
    const start = readTemplateStart(req.body);
    if (start.error) return res.status(400).json({ message: start.error });
    const overrides = readCreateOverrides(req.body);
    if (overrides.error) return res.status(400).json({ message: overrides.error });

    const gate = await preparePlanCreate(callerId);
    if (gate.status !== 200) {
      return res.status(gate.status).json(planGateBody(gate));
    }

    const shifted = shiftedTemplatePlan(template, start.date);
    const newId = uuidv4();
    const fields = templateFieldsFromPlan(template);
    const type = overrides.type || fields.type;
    const destination = overrides.destination
      || (type === 'plan' ? (fields.location || fields.destination) : fields.destination);
    const plan = new Plan({
      ...fields,
      _id: newId,
      type,
      name: named.name,
      destination: type === 'trip' ? (destination || 'Trip') : (fields.destination || ''),
      location: type === 'plan' ? (destination || fields.location || 'Event') : (fields.location || ''),
      timeZone: overrides.timeZone || fields.timeZone,
      budget: 0,
      startDate: shifted.startDate,
      endDate: shifted.endDate,
      timeFormat: await creatorTimeFormat(callerId),
      ownerId: callerId,
      sourcePlanId: '',
      linkedActivityIds: [],
    });
    const activityIds = new Map();
    const copies = shifted.activities.map((activity) => {
      const id = uuidv4();
      if (activity.snapshotKey) activityIds.set(String(activity.snapshotKey), id);
      const copy = { ...activity, _id: id, planId: newId, ownerId: String(callerId), cost: 0 };
      delete copy.snapshotKey;
      return copy;
    });
    try {
      await plan.save();
      await new PlanUser({ planId: newId, userId: callerId, role: 'Owner' }).save();
      if (copies.length) await Event.insertMany(copies);
      await copyTemplateTitleImageToPlan(template, newId);
      const stored = await Template.findById(templateId).select('attachments keepHeaderImage').lean();
      await copyTemplateFilesToPlan(
        { ...template, attachments: stored && stored.attachments },
        newId,
        callerId,
        activityIds,
      );
    } catch (err) {
      await Event.deleteMany({ planId: newId });
      await PlanUser.deleteMany({ planId: newId });
      await Plan.deleteOne({ _id: newId });
      throw err;
    }

    await logSupport({
      level: 'info',
      event: 'PlanFromTemplate',
      actorUserId: callerId,
      planId: newId,
      message: 'Plan created from template',
      extra: { templateId, name: named.name },
    });

    const saved = await Plan.findById(newId);
    return res.status(201).json({ plan: saved });
  } catch (err) {
    console.error('Create plan from template error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

module.exports = router;
