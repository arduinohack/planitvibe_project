const ChatMessage = require('../models/ChatMessage');
const { CHAT_TEXT_MAX } = ChatMessage;
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const User = require('../models/User');
const { canonicalMembershipRole } = require('../middleware/roleCheck');
const { memberDisplayName, memberMayPost } = require('./presence');

const CHAT_HISTORY_LIMIT = 50;
const GUEST_CHAT_MODES = new Set(['interact', 'read_only', 'none']);

function normalizeGuestChatMode(value) {
  return GUEST_CHAT_MODES.has(value) ? value : 'read_only';
}

// Owner and Collaborator always may read. A Guest may read unless the mode is none.
function guestMayReadChat(role, mode) {
  if (role !== 'Guest') return true;
  return mode === 'interact' || mode === 'read_only';
}

// Owner and Collaborator always may post. A Guest may post only in interact.
function guestMaySendChat(role, mode) {
  if (role === 'Owner' || role === 'Collaborator') return true;
  return role === 'Guest' && mode === 'interact';
}

function mongoReady() {
  const mongoose = require('mongoose');
  return Boolean(mongoose.connection && mongoose.connection.readyState === 1);
}

function createdAtIso(value) {
  const date = value instanceof Date ? value : new Date(value);
  if (Number.isNaN(date.getTime())) return new Date().toISOString();
  return date.toISOString();
}

function publicChatMessage(doc, name) {
  const label = typeof name === 'string' && name.trim() ? name.trim() : 'Member';
  return {
    id: String(doc._id),
    planId: String(doc.planId),
    userId: String(doc.userId),
    name: label,
    text: String(doc.text || ''),
    createdAt: createdAtIso(doc.createdAt),
  };
}

function readChatText(payload) {
  if (!payload || typeof payload !== 'object' || typeof payload.text !== 'string') {
    return '';
  }
  const text = payload.text.trim();
  if (!text || text.length > CHAT_TEXT_MAX) return '';
  return text;
}

// Same lookup the presence room uses to admit a member. Owner falls back to plan.ownerId.
async function planMembership(userId, planId) {
  const requested = typeof planId === 'string' ? planId.trim() : '';
  const uid = userId == null ? '' : String(userId).trim();
  if (!requested || !uid) return { ok: false };
  const plan = await Plan.findById(requested).select('ownerId guestChatMode').lean();
  if (!plan) return { ok: false };
  const membership = await PlanUser.findOne({
    planId: String(plan._id),
    userId: uid,
  }).select('role').lean();
  let role = canonicalMembershipRole(membership && membership.role);
  if (!role && String(plan.ownerId) === uid) role = 'Owner';
  if (!role) return { ok: false };
  return {
    ok: true,
    planId: String(plan._id),
    role,
    guestChatMode: normalizeGuestChatMode(plan.guestChatMode),
  };
}

async function loadPlanChat(planId) {
  if (!mongoReady()) throw new Error('unavailable');
  const id = planId == null ? '' : String(planId).trim();
  if (!id) return [];
  const rows = await ChatMessage.find({ planId: id })
    .sort({ createdAt: -1, _id: -1 })
    .limit(CHAT_HISTORY_LIMIT)
    .lean();
  rows.reverse();
  const userIds = [...new Set(rows.map((row) => String(row.userId)).filter(Boolean))];
  const users = userIds.length
    ? await User.find({ _id: { $in: userIds } }).select('firstName lastName email').lean()
    : [];
  const names = new Map(users.map((user) => [String(user._id), memberDisplayName(user)]));
  return rows.map((row) => publicChatMessage(row, names.get(String(row.userId))));
}

async function savePlanChatMessage({ planId, userId, text, name }) {
  if (!mongoReady()) throw new Error('unavailable');
  const doc = await ChatMessage.create({
    planId: String(planId),
    userId: String(userId),
    text,
  });
  return publicChatMessage(doc, name);
}

async function removePlanChat(planId) {
  const ids = (Array.isArray(planId) ? planId : [planId])
    .map((id) => (id == null ? '' : String(id).trim()))
    .filter(Boolean);
  if (!ids.length) return;
  await ChatMessage.deleteMany({ planId: { $in: ids } });
}

module.exports = {
  CHAT_HISTORY_LIMIT,
  CHAT_TEXT_MAX,
  normalizeGuestChatMode,
  guestMayReadChat,
  guestMaySendChat,
  planMembership,
  readChatText,
  loadPlanChat,
  savePlanChatMessage,
  removePlanChat,
  publicChatMessage,
};
