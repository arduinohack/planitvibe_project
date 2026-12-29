const { postXai } = require('./xai');
const { Event } = require('../models/Event');
const { apiKeyFromClient } = require('./xaiConfirmation');
const { logModelAttempt, recordAiUsage } = require('./aiUsage');
const {
  INSUFFICIENT_MESSAGE,
  usesServerKey,
  getBalance,
  deduct,
} = require('./aiCredits');
const { ACTIVITY_TYPES } = require('./activityTypeFields');
const { placementStart } = require('./activityChain');
const { createActivity } = require('../routes/events');
const { compareStoredOrder } = require('./activityTimes');

const XAI_ENDPOINT = 'https://api.x.ai/v1/responses';
const XAI_MODEL = 'grok-4.7';
const PLAN_DAY_CREDIT_COST = 1;
const NOT_CONFIGURED = 'AI is not configured';
const UNREADABLE = 'Could not plan this day';
const MAX_ACTIVITIES = 16;
const DESCRIPTION_MAX = 2000;

const TYPE_ALIASES = {
  dinner: 'dining',
  lunch: 'dining',
  breakfast: 'dining',
  brunch: 'dining',
  restaurant: 'dining',
  meal: 'dining',
  museum: 'attraction',
  sightseeing: 'attraction',
  walk: 'walking_or_cycling',
  walking: 'walking_or_cycling',
  train_ferry: 'train',
  trainferry: 'train',
  hotel: 'lodging',
};

const ALLOWED_TYPES = new Set([...ACTIVITY_TYPES, 'activity']);

const PLAN_DAY_SCHEMA = {
  type: 'object',
  additionalProperties: false,
  required: ['activities'],
  properties: {
    activities: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['type', 'name', 'location', 'durationMinutes'],
        properties: {
          type: { type: 'string' },
          name: { type: 'string' },
          location: { type: 'string' },
          durationMinutes: { type: 'integer' },
        },
      },
    },
  },
};

function clip(value, max) {
  const text = String(value ?? '').replace(/\s+/g, ' ').trim();
  if (!text) return '';
  if (text.length <= max) return text;
  return text.slice(0, max).trim();
}

function modelOutputText(data) {
  if (!data || typeof data !== 'object') return '';
  if (typeof data.output_text === 'string') return data.output_text;
  const output = Array.isArray(data.output) ? data.output : [];
  const chunks = [];
  for (const item of output) {
    const content = Array.isArray(item && item.content) ? item.content : [];
    for (const part of content) {
      if (part && typeof part.text === 'string') chunks.push(part.text);
    }
  }
  return chunks.join('');
}

function parseModelObject(raw) {
  const text = String(raw || '')
    .trim()
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/, '');
  if (!text) return null;
  try {
    const data = JSON.parse(text);
    if (!data || typeof data !== 'object' || Array.isArray(data)) return null;
    return data;
  } catch (_) {
    return null;
  }
}

function storedType(value) {
  const raw = clip(value, 40).toLowerCase();
  if (!raw) return 'activity';
  const aliased = TYPE_ALIASES[raw] || raw;
  if (ALLOWED_TYPES.has(aliased)) return aliased;
  return 'activity';
}

function durationMinutes(value) {
  const number = typeof value === 'number' ? value : Number(value);
  if (!Number.isInteger(number) || number < 0) return null;
  return number;
}

function proposedActivities(raw) {
  const rows = raw && Array.isArray(raw.activities) ? raw.activities : [];
  const activities = [];
  for (const row of rows) {
    if (!row || typeof row !== 'object' || Array.isArray(row)) continue;
    const name = clip(row.name, 120);
    const minutes = durationMinutes(row.durationMinutes);
    if (!name || minutes == null) continue;
    activities.push({
      type: storedType(row.type),
      name,
      location: clip(row.location, 200),
      durationMinutes: minutes,
    });
    if (activities.length >= MAX_ACTIVITIES) break;
  }
  return activities;
}

function planDayPrompt(plan, activities, description) {
  const lines = [
    'You propose one day of activities. Return JSON only.',
    'activities is the sequence in visit order.',
    'Each item has type, name, location, and durationMinutes.',
    `type is one of: activity, ${ACTIVITY_TYPES.join(', ')}.`,
    'durationMinutes is a whole number of minutes.',
    'location is place text. Do not invent a Google Place ID.',
    'Include travel the description asks for, such as train or walking.',
    'Do not change or repeat activities that are already on the plan unless the description asks to go there.',
    '',
    `Plan: ${clip(plan && plan.name, 120)}`,
    `Destination: ${clip(plan && plan.destination, 120)}`,
    `Time zone: ${clip(plan && plan.timeZone, 80)}`,
    'Existing activities (name | type | location):',
  ];
  const rows = (activities || []).slice(0, 80).map((activity) => [
    clip(activity.name, 80),
    clip(activity.type, 40),
    clip(activity.location, 80),
  ].join(' | '));
  if (!rows.length) lines.push('(none)');
  else lines.push(...rows);
  lines.push('', `Description: ${description}`);
  return lines.join('\n');
}

async function askPlanDayModel(prompt, apiKey, context) {
  const key = typeof apiKey === 'string' ? apiKey.trim() : '';
  if (!key) return { ok: false, error: NOT_CONFIGURED };
  try {
    const response = await postXai({
      endpoint: XAI_ENDPOINT,
      body: {
        model: XAI_MODEL,
        input: prompt,
        text: {
          format: {
            type: 'json_schema',
            name: 'plan_day',
            strict: true,
            schema: PLAN_DAY_SCHEMA,
          },
        },
      },
      headers: {
        Authorization: `Bearer ${key}`,
        'Content-Type': 'application/json',
      },
      timeout: 60000,
      validateStatus: () => true,
      userId: context && context.userId,
      planId: context && context.planId,
      function: 'PLAN_DAY',
    });
    const status = response && response.status;
    const ok = Boolean(response && status >= 200 && status < 300);
    const parsed = ok ? parseModelObject(modelOutputText(response && response.data)) : null;
    return {
      ok: Boolean(ok && parsed),
      parsed,
      data: response && response.data,
      error: ok ? 'invalid model response' : `status ${status || 0}`,
    };
  } catch (error) {
    const message = error && error.message ? error.message : 'request failed';
    return {
      ok: false,
      data: error && error.response && error.response.data,
      error: message,
    };
  }
}

async function noteInsufficient(userId, planId) {
  await recordAiUsage({
    userId,
    planId,
    feature: 'planDay',
    provider: 'server',
    usedUserKey: false,
    success: false,
    error: INSUFFICIENT_MESSAGE,
  });
}

async function defaultPlanDayStart(planId) {
  const start = await placementStart(planId);
  return start ? start.toISOString() : null;
}

// Propose does not write activities. The balance is checked before a server-key
// model call, and 1 credit is deducted after a usable proposal. A user key
// costs nothing for that call.
async function proposePlanDay({ plan, description, aiClient, userId }) {
  const planId = String(plan && plan._id || '');
  const usage = {
    userId: String(userId || ''),
    planId,
    feature: 'planDay',
    aiClient,
  };
  const modelKey = apiKeyFromClient(aiClient);
  if (!modelKey) return { status: 503, message: NOT_CONFIGURED };

  const serverCharge = usesServerKey(aiClient);
  if (serverCharge) {
    const balance = await getBalance(userId);
    if (balance < PLAN_DAY_CREDIT_COST) {
      await noteInsufficient(userId, planId);
      return { status: 402, message: INSUFFICIENT_MESSAGE };
    }
  }

  const existing = await Event.find({ planId })
    .select('name type location startTime endTime eventNum')
    .lean();
  existing.sort(compareStoredOrder);

  const asked = await askPlanDayModel(
    planDayPrompt(plan, existing, description),
    modelKey,
    { userId, planId },
  );
  const activities = asked.ok ? proposedActivities(asked.parsed) : [];
  if (!activities.length) {
    await logModelAttempt(usage, {
      aiClient,
      data: asked.data,
      fallbackModel: XAI_MODEL,
      success: false,
      error: asked.error || UNREADABLE,
      secret: modelKey,
    });
    return { status: 502, message: UNREADABLE };
  }

  if (serverCharge) {
    const paid = await deduct(userId, PLAN_DAY_CREDIT_COST);
    if (!paid.ok) {
      await noteInsufficient(userId, planId);
      return { status: 402, message: INSUFFICIENT_MESSAGE };
    }
  }

  await logModelAttempt(usage, {
    aiClient,
    data: asked.data,
    fallbackModel: XAI_MODEL,
    success: true,
    secret: modelKey,
  });
  return {
    status: 200,
    activities,
    defaultStart: await defaultPlanDayStart(planId),
  };
}

function reviewedActivities(raw) {
  if (!Array.isArray(raw)) return { error: 'Activities must be a list' };
  if (!raw.length) return { error: 'Choose at least one activity' };
  if (raw.length > MAX_ACTIVITIES) return { error: 'Too many activities' };
  const activities = [];
  for (const row of raw) {
    if (!row || typeof row !== 'object' || Array.isArray(row)) {
      return { error: 'Each activity needs a name, type, and duration' };
    }
    const name = clip(row.name, 120);
    const minutes = durationMinutes(row.durationMinutes);
    const type = storedType(row.type);
    if (!name || minutes == null) {
      return { error: 'Each activity needs a name, type, and duration' };
    }
    activities.push({
      type,
      name,
      location: clip(row.location, 200),
      durationMinutes: minutes,
    });
  }
  return { activities };
}

function parseStart(value) {
  if (value == null || value === '') return { empty: true };
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return { invalid: true };
  return { date };
}

// Insert writes only the accepted activities. Existing rows keep their times.
async function insertPlanDay({ planId, callerId, startTime, activities }) {
  const reviewed = reviewedActivities(activities);
  if (reviewed.error) return { status: 400, body: { message: reviewed.error } };
  const parsedStart = parseStart(startTime);
  if (parsedStart.invalid) {
    return { status: 400, body: { message: 'Start time is not a valid date' } };
  }

  const existing = await Event.find({ planId }).select('_id eventNum').lean();
  existing.sort(compareStoredOrder);
  let insertAfter = existing.length ? String(existing[existing.length - 1]._id) : '';
  let cursor = parsedStart.date || await placementStart(planId);
  if (!cursor) {
    return { status: 400, body: { message: 'Start time is required' } };
  }

  const created = [];
  for (const activity of reviewed.activities) {
    const body = {
      planId,
      name: activity.name,
      type: activity.type,
      location: activity.location,
      startTime: cursor.toISOString(),
      durationMinutes: activity.durationMinutes,
    };
    if (insertAfter) body.insertAfter = insertAfter;
    const result = await createActivity(callerId, body);
    if (!result || result.status !== 201 || !result.body || !result.body._id) {
      return {
        status: result && result.status ? result.status : 500,
        body: {
          message: (result && result.body && result.body.message) || 'Could not insert the day',
          created,
        },
      };
    }
    created.push(result.body);
    insertAfter = String(result.body._id);
    const end = result.body.endTime ? new Date(result.body.endTime) : null;
    if (!end || Number.isNaN(end.getTime())) {
      return { status: 500, body: { message: 'Could not insert the day', created } };
    }
    cursor = end;
  }
  return { status: 201, body: { activities: created } };
}

module.exports = {
  XAI_ENDPOINT,
  XAI_MODEL,
  PLAN_DAY_CREDIT_COST,
  DESCRIPTION_MAX,
  proposePlanDay,
  insertPlanDay,
  proposedActivities,
};
