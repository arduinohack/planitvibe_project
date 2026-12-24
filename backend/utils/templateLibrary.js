const fs = require('fs/promises');
const { v4: uuidv4 } = require('uuid');
const Attachment = require('../models/Attachment');
const Plan = require('../models/Plan');
const Template = require('../models/Template');
const { Event } = require('../models/Event');
const {
  absolutePath,
  saveBuffer,
  storageKeyFor,
  removeStored,
} = require('./attachmentStore');
const { compareStoredOrder } = require('./activityTimes');
const {
  libraryActivitySnapshot,
  earliestActivityStart,
} = require('./planTemplate');
const { creatorNameOf } = require('./publishedTemplate');

function asBuffer(value) {
  if (Buffer.isBuffer(value)) return value;
  if (value instanceof Uint8Array) return Buffer.from(value);
  return null;
}

function imageBytes(value) {
  if (!value) return null;
  const direct = asBuffer(value);
  if (direct) return direct.length > 0 ? direct : null;
  if (typeof value.value === 'function') {
    try {
      const raw = asBuffer(value.value(true));
      if (raw && raw.length > 0) return raw;
    } catch (_) { /* use the nested buffer below */ }
  }
  const nested = value.buffer ? asBuffer(value.buffer) : null;
  if (nested && nested.length > 0) return nested;
  return null;
}

async function planHasTitleImage(planId) {
  const plan = await Plan.findById(planId).select('+titleImage').lean();
  return Boolean(imageBytes(plan && plan.titleImage));
}

async function loadPlanTitleImage(planId) {
  const plan = await Plan.findById(planId).select('+titleImage +titleImageType').lean();
  const bytes = imageBytes(plan && plan.titleImage);
  if (!bytes) return null;
  return { bytes, type: (plan && plan.titleImageType) || 'image/jpeg' };
}

async function loadTemplateTitleImage(templateId) {
  const doc = await Template.findById(templateId).select('+titleImage +titleImageType').lean();
  const bytes = imageBytes(doc && doc.titleImage);
  if (!bytes) return null;
  return { bytes, type: (doc && doc.titleImageType) || 'image/jpeg' };
}

function linkReviewId(activityId, index) {
  return `${activityId}:${index}`;
}

async function reviewItems(planId) {
  const activities = await Event.find({ planId: String(planId) }).lean();
  activities.sort(compareStoredOrder);
  const links = [];
  for (const activity of activities) {
    const rows = Array.isArray(activity.urlLinks) ? activity.urlLinks : [];
    rows.forEach((link, index) => {
      if (!link || !link.linkUrl) return;
      links.push({
        id: linkReviewId(String(activity._id), index),
        activityId: String(activity._id),
        activityName: activity.name || 'Activity',
        linkName: link.linkName || '',
        linkUrl: link.linkUrl,
        planLevel: false,
      });
    });
  }
  const attachments = await Attachment.find({ planId: String(planId) })
    .sort({ createdAt: 1 })
    .lean();
  const names = new Map(activities.map((row) => [String(row._id), row.name || 'Activity']));
  return {
    links,
    attachments: attachments.map((row) => ({
      id: String(row._id),
      activityId: row.activityId || '',
      activityName: row.activityId ? (names.get(String(row.activityId)) || 'Activity') : '',
      filename: row.filename || '',
      planLevel: !row.activityId,
    })),
  };
}

async function copyFile(sourceKey, newId) {
  const full = absolutePath(sourceKey);
  if (!full) return null;
  let bytes;
  try {
    bytes = await fs.readFile(full);
  } catch (err) {
    if (err && err.code === 'ENOENT') return null;
    throw err;
  }
  const storageKey = storageKeyFor(newId);
  await saveBuffer(storageKey, bytes);
  return storageKey;
}

async function removeTemplateFiles(attachments) {
  for (const row of attachments || []) {
    if (row && row.storageKey) await removeStored(row.storageKey);
  }
}

async function snapshotKeptAttachments(planId, keepAttachmentIds) {
  if (!keepAttachmentIds || keepAttachmentIds.size === 0) return [];
  const rows = await Attachment.find({ planId: String(planId) })
    .select('+storageKey')
    .lean();
  const kept = [];
  for (const row of rows) {
    if (!keepAttachmentIds.has(String(row._id))) continue;
    const id = uuidv4();
    const storageKey = await copyFile(row.storageKey, id);
    if (!storageKey) continue;
    kept.push({
      key: id,
      sourceId: String(row._id),
      activityKey: row.activityId ? String(row.activityId) : '',
      planLevel: !row.activityId,
      filename: row.filename,
      mimeType: row.mimeType,
      size: row.size,
      storageKey,
    });
  }
  return kept;
}

async function libraryActivities(planId, keepLinkIds) {
  const activities = await Event.find({ planId: String(planId) }).lean();
  activities.sort(compareStoredOrder);
  const anchor = earliestActivityStart(activities);
  const anchorMs = anchor ? anchor.getTime() : null;
  return activities.map((activity) => libraryActivitySnapshot(activity, anchorMs, keepLinkIds));
}

async function copyTemplateFilesToPlan(template, planId, ownerId, activityIds) {
  const rows = Array.isArray(template.attachments) ? template.attachments : [];
  for (const row of rows) {
    if (!row || !row.storageKey) continue;
    const activityId = row.planLevel || !row.activityKey
      ? ''
      : (activityIds.get(String(row.activityKey)) || '');
    if (!row.planLevel && row.activityKey && !activityId) continue;
    const id = uuidv4();
    const storageKey = await copyFile(row.storageKey, id);
    if (!storageKey) continue;
    await Attachment.create({
      _id: id,
      activityId,
      planId: String(planId),
      uploadedBy: String(ownerId),
      filename: row.filename,
      mimeType: row.mimeType,
      size: row.size,
      storageKey,
    });
  }
}

async function copyTemplateTitleImageToPlan(template, planId) {
  if (!template || template.keepHeaderImage !== true) return;
  const image = await loadTemplateTitleImage(template._id);
  if (!image) return;
  await Plan.updateOne(
    { _id: planId },
    { $set: { titleImage: image.bytes, titleImageType: image.type || 'image/jpeg' } },
  );
}

module.exports = {
  creatorNameOf,
  planHasTitleImage,
  loadPlanTitleImage,
  reviewItems,
  snapshotKeptAttachments,
  libraryActivities,
  removeTemplateFiles,
  copyTemplateFilesToPlan,
  copyTemplateTitleImageToPlan,
};
