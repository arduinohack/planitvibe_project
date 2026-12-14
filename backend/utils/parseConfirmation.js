const { normalizeFlightNumber } = require('./airlines');

const MONTHS = {
  january: 1,
  jan: 1,
  february: 2,
  feb: 2,
  march: 3,
  mar: 3,
  april: 4,
  apr: 4,
  may: 5,
  june: 6,
  jun: 6,
  july: 7,
  jul: 7,
  august: 8,
  aug: 8,
  september: 9,
  sep: 9,
  sept: 9,
  october: 10,
  oct: 10,
  november: 11,
  nov: 11,
  december: 12,
  dec: 12,
};

const PLACE_STOP = new Set([
  'a',
  'an',
  'attached',
  'be',
  'confirm',
  'confirmed',
  'see',
  'tba',
  'tbd',
  'the',
  'your',
]);

function pad(value) {
  return String(value).padStart(2, '0');
}

function daysInMonth(year, month) {
  return new Date(Date.UTC(year, month, 0)).getUTCDate();
}

function hour24(hour, ampm) {
  if (!ampm) return hour;
  const mark = ampm.toLowerCase();
  if (mark === 'am') return hour === 12 ? 0 : hour;
  return hour === 12 ? 12 : hour + 12;
}

function formatWhen(year, month, day, time) {
  const date = `${year}-${pad(month)}-${pad(day)}`;
  if (!time) return date;
  return `${date}T${pad(time.hour)}:${pad(time.minute)}`;
}

function validDate(year, month, day) {
  if (month < 1 || month > 12 || day < 1) return false;
  return day <= daysInMonth(year, month);
}

function timeFrom(hourText, minuteText, ampm) {
  if (hourText == null || minuteText == null) return null;
  const hour = Number(hourText);
  const minute = Number(minuteText);
  if (!Number.isInteger(hour) || !Number.isInteger(minute)) return null;
  if (minute < 0 || minute > 59) return null;
  if (ampm) {
    if (hour < 1 || hour > 12) return null;
  } else if (hour < 0 || hour > 23) {
    return null;
  }
  return { hour: hour24(hour, ampm), minute };
}

const WEEKDAY = /^(?:monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thur|thu|friday|fri|saturday|sat|sunday|sun)\b[,.]?\s*/i;
const DEPART_LABEL = /^(?:departure|departs|depart|start)\b\s*[:#-]?\s*(.+)$/i;
const ARRIVE_LABEL = /^(?:arrival|arrives|arrive|end)\b\s*[:#-]?\s*(.+)$/i;
const LEG_KEYS = [
  'flightNumber',
  'origin',
  'destination',
  'originCode',
  'destinationCode',
  'start',
  'end',
];

function parseWhen(raw) {
  const text = String(raw || '').trim().replace(WEEKDAY, '');
  const patterns = [
    /^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{1,2}):(\d{2})(?:\s*([AaPp][Mm]))?)?\b/,
    /^(\d{1,2})\/(\d{1,2})\/(\d{4})(?:[ T](\d{1,2}):(\d{2})(?:\s*([AaPp][Mm]))?)?\b/,
    /^(january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sep|sept|october|oct|november|nov|december|dec)\s+(\d{1,2}),?\s+(\d{4})(?:[ T](\d{1,2}):(\d{2})(?:\s*([AaPp][Mm]))?)?\b/i,
    /^(\d{1,2})\s+(january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sep|sept|october|oct|november|nov|december|dec)\s+(\d{4})(?:[ T](\d{1,2}):(\d{2})(?:\s*([AaPp][Mm]))?)?\b/i,
  ];

  const iso = text.match(patterns[0]);
  if (iso) {
    const year = Number(iso[1]);
    const month = Number(iso[2]);
    const day = Number(iso[3]);
    if (!validDate(year, month, day)) return '';
    const time = timeFrom(iso[4], iso[5], iso[6]);
    if (iso[4] && !time) return '';
    return formatWhen(year, month, day, time);
  }

  const us = text.match(patterns[1]);
  if (us) {
    const month = Number(us[1]);
    const day = Number(us[2]);
    const year = Number(us[3]);
    if (!validDate(year, month, day)) return '';
    const time = timeFrom(us[4], us[5], us[6]);
    if (us[4] && !time) return '';
    return formatWhen(year, month, day, time);
  }

  const monthFirst = text.match(patterns[2]);
  if (monthFirst) {
    const month = MONTHS[monthFirst[1].toLowerCase()];
    const day = Number(monthFirst[2]);
    const year = Number(monthFirst[3]);
    if (!validDate(year, month, day)) return '';
    const time = timeFrom(monthFirst[4], monthFirst[5], monthFirst[6]);
    if (monthFirst[4] && !time) return '';
    return formatWhen(year, month, day, time);
  }

  const dayFirst = text.match(patterns[3]);
  if (dayFirst) {
    const day = Number(dayFirst[1]);
    const month = MONTHS[dayFirst[2].toLowerCase()];
    const year = Number(dayFirst[3]);
    if (!validDate(year, month, day)) return '';
    const time = timeFrom(dayFirst[4], dayFirst[5], dayFirst[6]);
    if (dayFirst[4] && !time) return '';
    return formatWhen(year, month, day, time);
  }

  return '';
}

function bookingToken(raw) {
  const token = String(raw || '').trim().split(/\s+/)[0].replace(/[.,;:]+$/g, '');
  if (!/^[A-Za-z0-9-]{5,10}$/.test(token)) return '';
  if (!/\d/.test(token) && !/^[A-Z0-9-]{5,8}$/.test(token)) return '';
  return token;
}

function cleanPlace(raw) {
  return String(raw || '').trim().replace(/[.,;]+$/g, '').trim();
}

function isPlace(raw) {
  const text = cleanPlace(raw);
  if (!text || text.length > 80) return false;
  if (/[.!?]/.test(text)) return false;
  const words = text.split(/\s+/);
  if (words.length > 8) return false;
  const meaningful = words.filter((word) => {
    const letters = word.toLowerCase().replace(/[^a-z0-9]/g, '');
    return letters && !PLACE_STOP.has(letters);
  });
  return meaningful.length > 0;
}

function labeled(line, pattern) {
  const match = line.match(pattern);
  if (!match) return '';
  return match[1].trim();
}

function remember(found, key, value) {
  if (!value || found[key]) return;
  found[key] = value;
}

function headingKind(line) {
  const text = line.trim().toLowerCase().replace(/[:#-]+$/g, '').trim();
  if (/^(original|previous|formerly|old|old itinerary|old flight|old schedule|previous itinerary|previous flight)$/.test(text)) {
    return 'old';
  }
  if (/^(new|new itinerary|new flight|new flight info|your new flight|your new flight info|updated itinerary|updated flight|updated schedule)$/.test(text)) {
    return 'new';
  }
  return '';
}

function looksLikeScheduleChange(text) {
  const lower = String(text || '').toLowerCase();
  if (/update\s*-\s*change/.test(lower)) return true;
  if (/your new flight/.test(lower)) return true;
  if (/schedule\s+change/.test(lower)) return true;
  return /new itinerary/.test(lower) && /(original|previous)/.test(lower);
}

// Keep the preamble and the new itinerary when the notice also prints the old one.
function preferNewItinerary(source) {
  const lines = source.split('\n');
  const kinds = lines.map((line) => headingKind(line));
  if (!kinds.includes('new') || !kinds.includes('old')) return source;
  const kept = [];
  let mode = 'keep';
  for (let index = 0; index < lines.length; index += 1) {
    if (kinds[index] === 'new') {
      mode = 'keep';
      continue;
    }
    if (kinds[index] === 'old') {
      mode = 'drop';
      continue;
    }
    if (mode === 'keep') kept.push(lines[index]);
  }
  return kept.join('\n');
}

function directionOf(line) {
  const text = line.trim().toLowerCase();
  if (/^outbound\b/.test(text)) return 'outbound';
  if (/^(return|inbound)\b/.test(text)) return 'return';
  return '';
}

function placeName(raw) {
  const text = cleanPlace(raw);
  const city = text.split(',')[0].trim();
  return city || text;
}

function compactCode(value) {
  return String(value || '').toUpperCase().replace(/[\s-]+/g, '');
}

function firstFlightNumber(text, skip) {
  const skipped = new Set((skip || []).map((value) => compactCode(value)).filter(Boolean));
  const pattern = /\b([A-Z]{2,3})\s*(\d{1,4}[A-Z]?)\b/gi;
  const source = String(text || '');
  let match = pattern.exec(source);
  while (match) {
    const parsed = normalizeFlightNumber(`${match[1]}${match[2]}`);
    if (parsed.number && !skipped.has(parsed.number) && !MONTH_FLIGHT.test(parsed.number)) {
      return parsed.number;
    }
    match = pattern.exec(source);
  }
  return '';
}

function scanLeg(text, direction, skip) {
  const leg = {};
  if (direction) leg.direction = direction;
  const lines = String(text || '').split('\n');
  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (!line || leg.flightNumber) continue;
    const wholeLine = normalizeFlightNumber(line);
    if (wholeLine.number && !(skip || []).includes(wholeLine.number)) {
      leg.flightNumber = wholeLine.number;
    }
  }
  if (!leg.flightNumber) {
    const foundNumber = firstFlightNumber(text, skip);
    if (foundNumber) leg.flightNumber = foundNumber;
  }

  const route = String(text || '').match(
    /([A-Za-z][A-Za-z .',/-]*?)\s*\(([A-Za-z]{3})\)\s*(?:to|->|→|–|—|-)\s*([A-Za-z][A-Za-z .',/-]*?)\s*\(([A-Za-z]{3})\)/i,
  );
  if (route) {
    leg.origin = placeName(route[1]);
    leg.originCode = route[2].toUpperCase();
    leg.destination = placeName(route[3]);
    leg.destinationCode = route[4].toUpperCase();
  } else {
    const places = [...String(text || '').matchAll(
      /([A-Za-z][A-Za-z .',/-]*?)\s*\(([A-Za-z]{3})\)/gi,
    )];
    if (places.length >= 2) {
      leg.origin = placeName(places[0][1]);
      leg.originCode = places[0][2].toUpperCase();
      leg.destination = placeName(places[1][1]);
      leg.destinationCode = places[1][2].toUpperCase();
    }
  }

  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (!line) continue;
    const startValue = labeled(line, DEPART_LABEL);
    if (startValue && !leg.start) {
      const when = parseWhen(startValue);
      if (when) leg.start = when;
    }
    const endValue = labeled(line, ARRIVE_LABEL);
    if (endValue && !leg.end) {
      const when = parseWhen(endValue);
      if (when) leg.end = when;
    }
  }
  return leg;
}

function legHasFields(leg) {
  return LEG_KEYS.some((key) => leg && leg[key]);
}

function copyMissing(found, leg) {
  if (!leg) return;
  for (const key of LEG_KEYS) {
    if (!found[key] && leg[key]) found[key] = leg[key];
  }
}

function legsFromItinerary(source, skip) {
  const chunks = [];
  let current = null;
  for (const rawLine of String(source || '').split('\n')) {
    const direction = directionOf(rawLine);
    if (direction) {
      current = { direction, lines: [] };
      chunks.push(current);
      continue;
    }
    if (current) current.lines.push(rawLine);
  }
  if (chunks.length < 2) return [];
  return chunks
    .map((chunk) => scanLeg(chunk.lines.join('\n'), chunk.direction, skip))
    .filter((leg) => legHasFields(leg));
}

const MONTH_FLIGHT = /^(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)/;
const WEEKDAY_INDEX = {
  sun: 0,
  sunday: 0,
  mon: 1,
  monday: 1,
  tue: 2,
  tues: 2,
  tuesday: 2,
  wed: 3,
  wednesday: 3,
  thu: 4,
  thur: 4,
  thurs: 4,
  thursday: 4,
  fri: 5,
  friday: 5,
  sat: 6,
  saturday: 6,
};

function weekdayIndex(name) {
  const index = WEEKDAY_INDEX[String(name || '').toLowerCase()];
  return index == null ? null : index;
}

// A date written as "Sun, Feb 07" has no year. Pick the nearby year that matches the weekday.
function yearForWeekday(month, day, weekday, now) {
  if (weekday == null || month < 1 || month > 12 || day < 1) return null;
  const clock = now instanceof Date ? now : new Date();
  const today = Date.UTC(clock.getUTCFullYear(), clock.getUTCMonth(), clock.getUTCDate());
  let bestYear = null;
  let bestInstant = null;
  let bestDistance = Infinity;
  const startYear = clock.getUTCFullYear() - 1;
  for (let year = startYear; year <= startYear + 3; year += 1) {
    if (!validDate(year, month, day)) continue;
    const instant = Date.UTC(year, month - 1, day);
    if (new Date(instant).getUTCDay() !== weekday) continue;
    const distance = Math.abs(instant - today);
    if (
      bestYear == null
      || distance < bestDistance
      || (distance === bestDistance && instant > bestInstant)
    ) {
      bestYear = year;
      bestInstant = instant;
      bestDistance = distance;
    }
  }
  return bestYear;
}

function weekdayOfDateInText(source, month, day) {
  const names = 'sunday|sun|monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thur|thu|friday|fri|saturday|sat';
  const months = 'january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sep|sept|october|oct|november|nov|december|dec';
  const pattern = new RegExp(
    `\\b(${names})\\b[,.]?\\s+(?:(${months})\\s+(\\d{1,2})|(\\d{1,2})\\s+(${months}))\\b`,
    'gi',
  );
  const text = String(source || '');
  let match = pattern.exec(text);
  while (match) {
    const foundMonth = MONTHS[(match[2] || match[5] || '').toLowerCase()];
    const foundDay = Number(match[3] || match[4]);
    if (foundMonth === month && foundDay === day) return weekdayIndex(match[1]);
    match = pattern.exec(text);
  }
  return null;
}

function confirmationInText(text) {
  const pattern = /confirmation(?:\s+(?:number|code|no\.?))?\s*[:#-]?\s*#?\s*([A-Z0-9]{5,8})\b/gi;
  const source = String(text || '');
  let match = pattern.exec(source);
  while (match) {
    const token = bookingToken(match[1]);
    if (token) return token;
    match = pattern.exec(source);
  }
  return '';
}

function clockLine(line) {
  const match = String(line || '').trim().match(/^(\d{1,2}):(\d{2})\s*([AaPp][Mm])$/);
  if (!match) return null;
  return timeFrom(match[1], match[2], match[3]);
}

function parseWeekdayDate(line) {
  const names = 'sunday|sun|monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thur|thu|friday|fri|saturday|sat';
  const months = 'january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sep|sept|october|oct|november|nov|december|dec';
  const text = String(line || '').trim();
  const monthFirst = text.match(new RegExp(`^(${names})\\b[,.]?\\s+(${months})\\s+(\\d{1,2})\\b`, 'i'));
  const dayFirst = monthFirst
    ? null
    : text.match(new RegExp(`^(${names})\\b[,.]?\\s+(\\d{1,2})\\s+(${months})\\b`, 'i'));
  const match = monthFirst || dayFirst;
  if (!match) return null;
  const weekday = weekdayIndex(match[1]);
  const month = MONTHS[(monthFirst ? match[2] : match[3]).toLowerCase()];
  const day = Number(monthFirst ? match[3] : match[2]);
  const year = yearForWeekday(month, day, weekday);
  if (!year || !validDate(year, month, day)) return null;
  return { year, month, day };
}

function cityLine(line) {
  const text = cleanPlace(line);
  if (!text || parseWeekdayDate(text) || clockLine(text)) return '';
  if (/\d/.test(text)) return '';
  if (!isPlace(text)) return '';
  if (text.split(/\s+/).length > 4) return '';
  return placeName(text);
}

function lineFlightNumber(line, skip) {
  const carrier = String(line || '').trim().match(/^delta(?:\s+air\s+lines)?\s+(\d{1,4}[a-z]?)$/i);
  if (carrier) {
    const parsed = normalizeFlightNumber(`DL${carrier[1]}`);
    if (parsed.number && !(skip || []).includes(parsed.number)) return parsed.number;
  }
  const wholeLine = normalizeFlightNumber(line);
  if (
    wholeLine.number
    && !(skip || []).includes(wholeLine.number)
    && !MONTH_FLIGHT.test(wholeLine.number)
  ) {
    return wholeLine.number;
  }
  return '';
}

function blockFromLines(flightNumber, bodyLines) {
  const leg = {};
  if (flightNumber) leg.flightNumber = flightNumber;
  let date = null;
  const places = [];
  const times = [];
  for (const rawLine of bodyLines) {
    const line = rawLine.trim();
    if (!line) continue;
    const foundDate = parseWeekdayDate(line);
    if (foundDate && !date) {
      date = foundDate;
      continue;
    }
    const clock = clockLine(line);
    if (clock) {
      times.push(clock);
      continue;
    }
    const city = cityLine(line);
    if (city) places.push(city);
  }
  if (places[0]) leg.origin = places[0];
  if (places[1]) leg.destination = places[1];
  if (date && times[0]) leg.start = formatWhen(date.year, date.month, date.day, times[0]);
  if (date && times[1]) leg.end = formatWhen(date.year, date.month, date.day, times[1]);
  return leg;
}

function splitFlightBlocks(lines, skip) {
  const blocks = [];
  let current = null;
  for (const line of lines) {
    if (!line) continue;
    const number = lineFlightNumber(line, skip);
    if (number) {
      current = { flightNumber: number, lines: [] };
      blocks.push(current);
      continue;
    }
    if (current) current.lines.push(line);
  }
  return blocks.map((block) => blockFromLines(block.flightNumber, block.lines));
}

function samePlace(left, right) {
  return String(left || '').trim().toLowerCase() === String(right || '').trim().toLowerCase();
}

function assignDirections(legs) {
  if (legs.length === 2 && !legs[0].direction && !legs[1].direction) {
    const reverses = samePlace(legs[0].destination, legs[1].origin)
      && samePlace(legs[0].origin, legs[1].destination);
    if (reverses) {
      legs[0].direction = 'outbound';
      legs[1].direction = 'return';
    }
  }
  return legs;
}

// Delta prints UPDATE - CHANGE, then the new flight, then the previous flight.
function updateChangeLegs(source, skip) {
  const lines = String(source || '').split('\n').map((line) => line.trim());
  const sections = [];
  let current = null;
  for (const line of lines) {
    if (/^update\s*-\s*change$/i.test(line)) {
      current = [];
      sections.push(current);
      continue;
    }
    if (/^flight\b.*\bseat\b/i.test(line)) {
      current = null;
      continue;
    }
    if (current) current.push(line);
  }
  const legs = [];
  for (const section of sections) {
    const blocks = splitFlightBlocks(section, skip);
    if (blocks[0] && legHasFields(blocks[0])) legs.push(blocks[0]);
  }
  return assignDirections(legs);
}

function applyScheduleDetails(found, focused, original) {
  const code = confirmationInText(original);
  if (code && !found.bookingReference) found.bookingReference = code;
  const skip = [compactCode(found.bookingReference), compactCode(found.confirmation)];
  const changed = updateChangeLegs(focused, skip);
  const legs = changed.length >= 2 ? changed : legsFromItinerary(focused, skip);
  if (legs.length >= 2) {
    found.legs = legs;
    copyMissing(found, legs.find((leg) => leg.direction === 'outbound') || legs[0]);
  } else {
    copyMissing(found, scanLeg(focused, '', skip));
  }
  if (looksLikeScheduleChange(original) && found.bookingReference && !found.confirmation) {
    found.confirmation = found.bookingReference;
  }
}

function parseConfirmation(text, type) {
  const kind = String(type || '').trim().toLowerCase();
  const source = String(text || '').replace(/\r\n/g, '\n');
  const found = {};
  const focused = kind === 'flight' ? preferNewItinerary(source) : source;
  const lines = focused.split('\n');

  const bookingLabel = /^(?:booking\s+reference|booking\s+ref|booking\s+id|booking\s+number|confirmation\s+code|confirmation\s+number|confirmation|record\s+locator|pnr|reservation\s+number|reservation\s+code)\b\s*[:#-]?\s*(.+)$/i;
  const hotelLabel = /^(?:hotel(?:\s+name)?|property)\b\s*[:#-]\s*(.+)$/i;
  const originLabel = /^(?:from|origin|departure\s+airport|departing\s+from|departs\s+from)\b\s*[:#-]\s*(.+)$/i;
  const destinationLabel = /^(?:to|destination|arrival\s+airport|arriving\s+at|arrives\s+at)\b\s*[:#-]\s*(.+)$/i;
  const flightStart = /^(?:departure|departs|depart|start)\b\s*[:#-]?\s*(.+)$/i;
  const flightEnd = /^(?:arrival|arrives|arrive|end)\b\s*[:#-]?\s*(.+)$/i;
  const hotelStart = /^(?:check-?in|check\s+in|arrival|arrives|arrive|start)\b\s*[:#-]?\s*(.+)$/i;
  const hotelEnd = /^(?:check-?out|check\s+out|departure|departs|depart|end)\b\s*[:#-]?\s*(.+)$/i;

  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (!line) continue;

    const booking = bookingToken(labeled(line, bookingLabel));
    if (booking) remember(found, 'bookingReference', booking);

    if (kind === 'lodging') {
      const hotel = cleanPlace(labeled(line, hotelLabel));
      if (hotel && isPlace(hotel) && !parseWhen(hotel)) {
        remember(found, 'name', hotel);
      }
    }

    if (kind === 'flight') {
      const origin = cleanPlace(labeled(line, originLabel));
      if (origin && isPlace(origin) && !parseWhen(origin)) {
        remember(found, 'origin', origin);
      }
      const destination = cleanPlace(labeled(line, destinationLabel));
      if (destination && isPlace(destination) && !parseWhen(destination)) {
        remember(found, 'destination', destination);
      }
      const route = line.match(/^([A-Z]{3})\s*(?:to|->|→|–|-)\s*([A-Z]{3})$/);
      if (route) {
        remember(found, 'origin', route[1]);
        remember(found, 'destination', route[2]);
      }
      const flightLine = line.match(/^(?:flight(?:\s*(?:number|no\.?|#))?|flt)\b\s*[:#-]?\s*(.+)$/i);
      if (flightLine) {
        const flightNumber = normalizeFlightNumber(flightLine[1]);
        if (flightNumber.number) remember(found, 'flightNumber', flightNumber.number);
      }
    }

    const startLabel = kind === 'lodging' ? hotelStart : flightStart;
    const endLabel = kind === 'lodging' ? hotelEnd : flightEnd;
    const startValue = labeled(line, startLabel);
    if (startValue) {
      const when = parseWhen(startValue);
      if (when) remember(found, 'start', when);
      else if (kind === 'flight' && isPlace(startValue)) {
        remember(found, 'origin', cleanPlace(startValue));
      }
    }
    const endValue = labeled(line, endLabel);
    if (endValue) {
      const when = parseWhen(endValue);
      if (when) remember(found, 'end', when);
      else if (kind === 'flight' && isPlace(endValue)) {
        remember(found, 'destination', cleanPlace(endValue));
      }
    }
  }

  if (kind === 'flight') applyScheduleDetails(found, focused, source);
  return found;
}

module.exports = {
  parseConfirmation,
  yearForWeekday,
  weekdayOfDateInText,
};
