const { DateTime, IANAZone } = require('luxon');

const MAX_DAY_RANGE = 62;
const MAX_HOUR_RANGE = 14;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const CLOCK_RE = /^([01]\d|2[0-3]):[0-5]\d$/;
const CLOCK_END_RE = /^(([01]\d|2[0-3]):[0-5]\d|24:00)$/;

function planZone(value) {
  const zone = typeof value === 'string' ? value.trim() : '';
  if (zone && IANAZone.isValidZone(zone)) return zone;
  return 'UTC';
}

function parseDateOnly(value) {
  if (typeof value !== 'string' || !DATE_RE.test(value.trim())) return null;
  const text = value.trim();
  const date = DateTime.fromISO(text, { zone: 'UTC' });
  if (!date.isValid || date.toISODate() !== text) return null;
  return text;
}

function parseClock(value, { allowEndOfDay = false } = {}) {
  if (typeof value !== 'string') return null;
  const text = value.trim();
  if (allowEndOfDay ? CLOCK_END_RE.test(text) : CLOCK_RE.test(text)) return text;
  return null;
}

function clockMinutes(value) {
  if (value === '24:00') return 24 * 60;
  const [hours, minutes] = value.split(':').map(Number);
  return hours * 60 + minutes;
}

function minutesClock(total) {
  if (total >= 24 * 60) return '24:00';
  const hours = Math.floor(total / 60);
  const minutes = total % 60;
  return `${String(hours).padStart(2, '0')}:${String(minutes).padStart(2, '0')}`;
}

function readQuery(body, timeZone) {
  const source = body && typeof body === 'object' && !Array.isArray(body) ? body : {};
  const startDate = parseDateOnly(source.startDate);
  const endDate = parseDateOnly(source.endDate);
  if (!startDate || !endDate) {
    return { error: 'startDate and endDate must be YYYY-MM-DD' };
  }
  if (endDate < startDate) {
    return { error: 'endDate must be on or after startDate' };
  }
  const start = DateTime.fromISO(startDate, { zone: 'UTC' });
  const end = DateTime.fromISO(endDate, { zone: 'UTC' });
  const dayCount = Math.round(end.diff(start, 'days').days) + 1;
  if (dayCount > MAX_DAY_RANGE) {
    return { error: `Date range cannot exceed ${MAX_DAY_RANGE} days` };
  }

  const hasWindowStart = Object.prototype.hasOwnProperty.call(source, 'windowStart')
    && source.windowStart != null
    && String(source.windowStart).trim() !== '';
  const hasWindowEnd = Object.prototype.hasOwnProperty.call(source, 'windowEnd')
    && source.windowEnd != null
    && String(source.windowEnd).trim() !== '';
  if (hasWindowStart !== hasWindowEnd) {
    return { error: 'windowStart and windowEnd must both be set' };
  }
  let windowStart = '00:00';
  let windowEnd = '24:00';
  if (hasWindowStart) {
    windowStart = parseClock(source.windowStart);
    windowEnd = parseClock(source.windowEnd, { allowEndOfDay: true });
    if (!windowStart || !windowEnd) {
      return { error: 'windowStart and windowEnd must be HH:MM' };
    }
    if (clockMinutes(windowEnd) <= clockMinutes(windowStart)) {
      return { error: 'windowEnd must be after windowStart' };
    }
  }

  let granularity = 'day';
  if (source.granularity != null && String(source.granularity).trim() !== '') {
    granularity = String(source.granularity).trim();
    if (granularity !== 'day' && granularity !== 'hour') {
      return { error: 'granularity must be day or hour' };
    }
  }
  if (granularity === 'hour' && dayCount > MAX_HOUR_RANGE) {
    return { error: `Hourly range cannot exceed ${MAX_HOUR_RANGE} days` };
  }

  return {
    startDate,
    endDate,
    windowStart,
    windowEnd,
    granularity,
    timeZone: planZone(timeZone),
    dayCount,
  };
}

function eachDate(startDate, endDate) {
  const dates = [];
  let cursor = DateTime.fromISO(startDate, { zone: 'UTC' });
  const last = DateTime.fromISO(endDate, { zone: 'UTC' });
  while (cursor <= last) {
    dates.push(cursor.toISODate());
    cursor = cursor.plus({ days: 1 });
  }
  return dates;
}

function zonedInstant(date, clock, zone) {
  if (clock === '24:00') {
    return DateTime.fromISO(date, { zone }).plus({ days: 1 }).startOf('day');
  }
  const [hour, minute] = clock.split(':').map(Number);
  return DateTime.fromISO(date, { zone }).set({
    hour,
    minute,
    second: 0,
    millisecond: 0,
  });
}

function rangeBounds(query) {
  const start = zonedInstant(query.startDate, query.windowStart, query.timeZone);
  const end = zonedInstant(query.endDate, query.windowEnd, query.timeZone);
  return {
    timeMin: start.toUTC().toISO(),
    timeMax: end.toUTC().toISO(),
  };
}

function parseBlock(block) {
  const start = Date.parse(block && block.start);
  const end = Date.parse(block && block.end);
  if (Number.isNaN(start) || Number.isNaN(end) || end <= start) return null;
  return { start, end };
}

function clipBlocks(blocks, rangeStartMs, rangeEndMs) {
  const clipped = [];
  for (const block of blocks || []) {
    const parsed = parseBlock(block);
    if (!parsed) continue;
    const start = Math.max(parsed.start, rangeStartMs);
    const end = Math.min(parsed.end, rangeEndMs);
    if (end <= start) continue;
    clipped.push({
      start: new Date(start).toISOString(),
      end: new Date(end).toISOString(),
    });
  }
  return clipped;
}

function person(member) {
  return { userId: member.userId, name: member.name };
}

function slotSummary(members, rangeStartMs, rangeEndMs) {
  const free = [];
  const busy = [];
  const notConnected = [];
  for (const member of members) {
    if (!member.connected) {
      notConnected.push(person(member));
      continue;
    }
    const blocks = clipBlocks(member.blocks, rangeStartMs, rangeEndMs);
    if (blocks.length) busy.push({ ...person(member), blocks });
    else free.push(person(member));
  }
  return { free, busy, notConnected };
}

function buildSummary(query, members) {
  const days = [];
  const hours = [];
  for (const date of eachDate(query.startDate, query.endDate)) {
    const dayStart = zonedInstant(date, query.windowStart, query.timeZone);
    const dayEnd = zonedInstant(date, query.windowEnd, query.timeZone);
    days.push({
      date,
      ...slotSummary(members, dayStart.toMillis(), dayEnd.toMillis()),
    });
    if (query.granularity !== 'hour') continue;
    let cursor = clockMinutes(query.windowStart);
    const endMinutes = clockMinutes(query.windowEnd);
    while (cursor < endMinutes) {
      const next = Math.min(cursor + 60, endMinutes);
      const slotStart = zonedInstant(date, minutesClock(cursor), query.timeZone);
      const slotEnd = next >= 24 * 60
        ? zonedInstant(date, '24:00', query.timeZone)
        : zonedInstant(date, minutesClock(next), query.timeZone);
      hours.push({
        date,
        start: minutesClock(cursor),
        end: minutesClock(next),
        ...slotSummary(members, slotStart.toMillis(), slotEnd.toMillis()),
      });
      cursor = next;
    }
  }
  return { days, hours };
}

function displayName(user) {
  if (!user) return '';
  const first = typeof user.firstName === 'string' ? user.firstName.trim() : '';
  const last = typeof user.lastName === 'string' ? user.lastName.trim() : '';
  const name = `${first} ${last}`.trim();
  if (name) return name;
  return typeof user.email === 'string' ? user.email.trim() : '';
}

module.exports = {
  MAX_DAY_RANGE,
  MAX_HOUR_RANGE,
  planZone,
  readQuery,
  rangeBounds,
  buildSummary,
  displayName,
  clipBlocks,
};
