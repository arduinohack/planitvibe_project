const DESCRIPTION_MAX = 500;
const SNAPSHOT_SKIP = new Set([
  '_id',
  'id',
  '__v',
  'createdAt',
  'updatedAt',
  'planId',
  'ownerId',
]);

function readTemplateName(body) {
  if (!body || !Object.prototype.hasOwnProperty.call(body, 'name') || body.name == null) {
    return { error: 'Name is required.' };
  }
  if (typeof body.name !== 'string') return { error: 'Name must be text.' };
  const name = body.name.trim();
  if (!name) return { error: 'Name is required.' };
  return { name };
}

function readTemplateDescription(body, { required = false } = {}) {
  if (!body || body.description == null || body.description === '') {
    return required ? { error: 'Description is required.' } : { text: '' };
  }
  if (typeof body.description !== 'string') {
    return { error: 'Description must be text.' };
  }
  const text = body.description.trim();
  if (!text) return required ? { error: 'Description is required.' } : { text: '' };
  if (text.length > DESCRIPTION_MAX) return { error: 'Description is too long.' };
  return { text };
}

function readTemplatePrice(body) {
  if (!body || body.price == null || body.price === '') return { price: 0 };
  const value = typeof body.price === 'number' ? body.price : Number(body.price);
  if (!Number.isFinite(value) || value < 0) {
    return { error: 'Price must be zero or more.' };
  }
  return { price: Math.round(value * 100) / 100 };
}

function readIdList(value) {
  if (value == null) return { ids: [] };
  if (!Array.isArray(value)) return { error: 'Kept items must be a list.' };
  const ids = [];
  for (const item of value) {
    if (typeof item !== 'string' && typeof item !== 'number') {
      return { error: 'Kept items must be a list.' };
    }
    const id = String(item).trim();
    if (id) ids.push(id);
  }
  return { ids };
}

function readTemplateStart(body) {
  if (!body || body.startDate == null) return { error: 'Start date is required.' };
  if (typeof body.startDate !== 'string') return { error: 'Enter a valid date.' };
  const text = body.startDate.trim();
  if (!text) return { error: 'Start date is required.' };
  const day = /^(\d{4})-(\d{2})-(\d{2})$/.exec(text);
  if (day) {
    const year = Number(day[1]);
    const month = Number(day[2]);
    const date = Number(day[3]);
    const utc = Date.UTC(year, month - 1, date);
    const check = new Date(utc);
    if (
      check.getUTCFullYear() !== year
      || check.getUTCMonth() !== month - 1
      || check.getUTCDate() !== date
    ) {
      return { error: 'Enter a valid date.' };
    }
    return { date: check };
  }
  const parsed = new Date(text);
  if (Number.isNaN(parsed.getTime())) return { error: 'Enter a valid date.' };
  return { date: parsed };
}

function asDate(value) {
  if (value == null || value === '') return null;
  const date = value instanceof Date ? value : new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

function utcDayStart(value) {
  const date = asDate(value);
  if (!date) return null;
  return Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate());
}

function dayShiftMs(anchor, target) {
  const from = utcDayStart(anchor);
  const to = utcDayStart(target);
  if (from == null || to == null) return 0;
  return to - from;
}

function shiftInstant(value, delta) {
  const date = asDate(value);
  if (!date) return null;
  return new Date(date.getTime() + (delta || 0));
}

function snapshotValue(value) {
  if (value == null) return value;
  if (value instanceof Date) return new Date(value.getTime());
  if (Array.isArray(value)) return value.map(snapshotValue);
  if (typeof value === 'object') {
    const next = {};
    for (const [key, inner] of Object.entries(value)) {
      if (SNAPSHOT_SKIP.has(key)) continue;
      next[key] = snapshotValue(inner);
    }
    return next;
  }
  return value;
}

function activitySnapshot(source) {
  return snapshotValue(source);
}

function earliestActivityStart(activities) {
  let earliest = null;
  for (const activity of activities || []) {
    const start = asDate(activity && activity.startTime);
    if (!start) continue;
    if (!earliest || start < earliest) earliest = start;
  }
  return earliest;
}

function assignShift(target, key, delta) {
  if (target[key] == null || target[key] === '') return;
  const next = shiftInstant(target[key], delta);
  if (next) target[key] = next;
}

function shiftSnapshot(snapshot, delta) {
  const next = snapshotValue(snapshot);
  assignShift(next, 'startTime', delta);
  assignShift(next, 'endTime', delta);
  if (Array.isArray(next.legs)) {
    next.legs = next.legs.map((leg) => {
      const copy = snapshotValue(leg);
      assignShift(copy, 'departure', delta);
      assignShift(copy, 'arrival', delta);
      return copy;
    });
  }
  if (Array.isArray(next.subEvents)) {
    next.subEvents = next.subEvents.map((sub) => shiftSnapshot(sub, delta));
  }
  return next;
}

function templateFieldsFromPlan(source) {
  return {
    type: source.type,
    destination: source.destination || '',
    location: source.location || '',
    timeZone: source.timeZone || '',
    budget: 0,
    hiddenFields: Array.isArray(source.hiddenFields) ? [...source.hiddenFields] : [],
    planningState: 'initial',
    autoCalculateStartDate: source.autoCalculateStartDate === true,
    autoCalculateEndDate: source.autoCalculateEndDate === true,
    startDate: null,
    endDate: null,
  };
}

function offsetMs(value, anchorMs) {
  const date = asDate(value);
  if (!date || anchorMs == null) return null;
  return date.getTime() - anchorMs;
}

function keptLinks(links, activityId, keepLinkIds) {
  if (!Array.isArray(links) || !keepLinkIds || keepLinkIds.size === 0) return [];
  const kept = [];
  links.forEach((link, index) => {
    if (!link || typeof link !== 'object') return;
    const id = `${activityId}:${index}`;
    if (!keepLinkIds.has(id)) return;
    kept.push({
      linkName: typeof link.linkName === 'string' ? link.linkName : '',
      linkUrl: typeof link.linkUrl === 'string' ? link.linkUrl : '',
      linkTitle: typeof link.linkTitle === 'string' ? link.linkTitle : '',
    });
  });
  return kept.filter((link) => link.linkUrl);
}

function normalizeInstant(value, anchorMs) {
  const date = asDate(value);
  if (!date || anchorMs == null) return null;
  const day = utcDayStart(new Date(anchorMs));
  if (day == null) return null;
  return new Date(date.getTime() - day);
}

// Library snapshot: shared fields, $0 cost, relative offsets, no live ids.
function libraryActivitySnapshot(source, anchorMs, keepLinkIds) {
  const snap = activitySnapshot(source);
  const activityId = source && source._id != null ? String(source._id) : '';
  snap.snapshotKey = activityId;
  snap.cost = 0;
  snap.startOffsetMs = offsetMs(source && source.startTime, anchorMs);
  snap.endOffsetMs = offsetMs(source && source.endTime, anchorMs);
  snap.startTime = normalizeInstant(source && source.startTime, anchorMs);
  snap.endTime = normalizeInstant(source && source.endTime, anchorMs);
  snap.urlLinks = keptLinks(source && source.urlLinks, activityId, keepLinkIds);
  if (Array.isArray(snap.legs)) {
    snap.legs = snap.legs.map((leg, index) => {
      const raw = Array.isArray(source && source.legs) ? source.legs[index] : leg;
      const copy = snapshotValue(leg);
      copy.departureOffsetMs = offsetMs(raw && raw.departure, anchorMs);
      copy.arrivalOffsetMs = offsetMs(raw && raw.arrival, anchorMs);
      copy.departure = normalizeInstant(raw && raw.departure, anchorMs);
      copy.arrival = normalizeInstant(raw && raw.arrival, anchorMs);
      return copy;
    });
  }
  if (Array.isArray(snap.subEvents)) {
    snap.subEvents = (source.subEvents || []).map((sub) => (
      libraryActivitySnapshot(sub, anchorMs, keepLinkIds)
    ));
  }
  return snap;
}

function escapeRegExp(value) {
  return String(value).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function librarySearchFilter(query) {
  const q = typeof query === 'string' ? query.trim() : '';
  if (!q) return {};
  const pattern = new RegExp(escapeRegExp(q), 'i');
  return { $or: [{ name: pattern }, { description: pattern }] };
}

function libraryCard(doc) {
  return {
    _id: String(doc._id),
    id: String(doc._id),
    ownerId: doc.ownerId || '',
    ownerName: doc.creatorName || 'A PlanItVibe member',
    creatorName: doc.creatorName || 'A PlanItVibe member',
    name: doc.name || '',
    description: doc.description || '',
    sourcePlanId: doc.sourcePlanId || '',
    type: doc.type || 'trip',
    destination: doc.destination || '',
    location: doc.location || '',
    timeZone: doc.timeZone || '',
    price: typeof doc.price === 'number' ? doc.price : 0,
    keepHeaderImage: doc.keepHeaderImage === true,
  };
}

// Move every activity by whole UTC days so the earliest start lands on [target].
// Plan dates move by that same gap. Clock times stay put.
function shiftedTemplatePlan(template, targetDate) {
  const activities = Array.isArray(template.activities) ? template.activities : [];
  const anchor = earliestActivityStart(activities) || template.startDate || null;
  const delta = anchor ? dayShiftMs(anchor, targetDate) : 0;
  let startDate = template.startDate ? shiftInstant(template.startDate, delta) : null;
  let endDate = template.endDate ? shiftInstant(template.endDate, delta) : null;
  if (!startDate) {
    const day = utcDayStart(targetDate);
    startDate = day == null ? null : new Date(day);
  }
  const shifted = activities.map((activity) => {
    const next = shiftSnapshot(activity, delta);
    next.cost = 0;
    delete next.startOffsetMs;
    delete next.endOffsetMs;
    if (Array.isArray(next.legs)) {
      next.legs = next.legs.map((leg) => {
        const copy = { ...leg };
        delete copy.departureOffsetMs;
        delete copy.arrivalOffsetMs;
        return copy;
      });
    }
    return next;
  });
  if (!endDate && shifted.length) {
    let latest = null;
    for (const activity of shifted) {
      const end = asDate(activity.endTime) || asDate(activity.startTime);
      if (end && (!latest || end > latest)) latest = end;
    }
    endDate = latest;
  }
  return {
    startDate,
    endDate,
    activities: shifted,
  };
}

module.exports = {
  DESCRIPTION_MAX,
  readTemplateName,
  readTemplateDescription,
  readTemplatePrice,
  readTemplateStart,
  readIdList,
  activitySnapshot,
  libraryActivitySnapshot,
  templateFieldsFromPlan,
  shiftedTemplatePlan,
  librarySearchFilter,
  libraryCard,
  earliestActivityStart,
};
