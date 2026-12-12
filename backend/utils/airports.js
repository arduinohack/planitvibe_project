function normalizeAirportCode(value) {
  if (value == null || value === '') return { code: '' };
  if (typeof value !== 'string') return { error: 'Airport code must be 3 letters' };
  const code = value.trim().toUpperCase();
  if (!code) return { code: '' };
  if (!/^[A-Z]{3}$/.test(code)) return { error: 'Airport code must be 3 letters' };
  return { code };
}

function splitCodedPlace(value) {
  const text = String(value || '').trim();
  if (!text) return null;
  const dashed = text.match(/^([A-Za-z]{3})\s*[–—-]\s*(.+)$/);
  if (dashed) {
    return { code: dashed[1].toUpperCase(), name: dashed[2].trim() };
  }
  const parsed = normalizeAirportCode(text);
  if (parsed.code && text.toUpperCase() === parsed.code) {
    return { code: parsed.code, name: '' };
  }
  return null;
}

function airportName(airport) {
  return airport && typeof airport.name === 'string' ? airport.name.trim() : '';
}

// A confirmed code keeps the code and, when the airport is known, its name.
function fillAirportName(airports, code) {
  const parsed = normalizeAirportCode(code);
  if (parsed.error || !parsed.code) return parsed;
  const rows = Array.isArray(airports) ? airports : [];
  for (const airport of rows) {
    const stored = normalizeAirportCode(airport && airport.code);
    if (stored.code !== parsed.code) continue;
    return { code: parsed.code, name: airportName(airport), city: airport.city || '' };
  }
  return { code: parsed.code, name: '' };
}

function applyParsedAirportCodes(found, airports) {
  const source = found && typeof found === 'object' ? found : {};
  const next = { ...source };
  const byCode = new Map();
  for (const airport of airports || []) {
    const stored = normalizeAirportCode(airport && airport.code);
    if (stored.code) byCode.set(stored.code, airport);
  }
  for (const side of ['origin', 'destination']) {
    const codeKey = `${side}Code`;
    const fromField = splitCodedPlace(next[codeKey]);
    const fromPlace = splitCodedPlace(next[side]);
    const code = (fromField && fromField.code) || (fromPlace && fromPlace.code) || '';
    if (!code) continue;
    next[codeKey] = code;
    const known = byCode.get(code);
    const writtenName = fromPlace && fromPlace.name;
    if (known && airportName(known)) {
      const current = String(next[side] || '').trim();
      if (!current || current.toUpperCase() === code || writtenName) {
        next[side] = airportName(known);
      }
    } else if (writtenName) {
      next[side] = writtenName;
    }
  }
  if (Array.isArray(source.legs)) {
    next.legs = source.legs.map((leg) => applyParsedAirportCodes(leg, airports));
  }
  return next;
}

function codesInConfirmation(found) {
  const codes = new Set();
  const sources = [found];
  if (found && Array.isArray(found.legs)) sources.push(...found.legs);
  for (const source of sources) {
    if (!source || typeof source !== 'object') continue;
    for (const key of ['originCode', 'destinationCode', 'origin', 'destination']) {
      const split = splitCodedPlace(source[key]);
      if (split && split.code) codes.add(split.code);
    }
  }
  return [...codes];
}

function parseCsv(text) {
  const rows = [];
  let row = [];
  let cell = '';
  let quoted = false;
  const source = String(text || '').replace(/^\uFEFF/, '');
  for (let index = 0; index < source.length; index += 1) {
    const ch = source[index];
    if (quoted) {
      if (ch === '"') {
        if (source[index + 1] === '"') {
          cell += '"';
          index += 1;
        } else {
          quoted = false;
        }
      } else {
        cell += ch;
      }
      continue;
    }
    if (ch === '"') {
      quoted = true;
    } else if (ch === ',') {
      row.push(cell);
      cell = '';
    } else if (ch === '\n') {
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else if (ch !== '\r') {
      cell += ch;
    }
  }
  if (cell.length || row.length) {
    row.push(cell);
    rows.push(row);
  }
  return rows;
}

function column(header, name) {
  return header.findIndex((cell) => cell.trim() === name);
}

// OurAirports airports.csv. Rows without a 3-letter IATA code are skipped.
function airportsFromOurAirportsCsv(text) {
  const table = parseCsv(text);
  if (!table.length) return [];
  const header = table[0];
  const codeIndex = column(header, 'iata_code');
  const nameIndex = column(header, 'name');
  const cityIndex = column(header, 'municipality');
  if (codeIndex < 0 || nameIndex < 0) return [];
  const airports = [];
  const seen = new Set();
  for (const cells of table.slice(1)) {
    const parsed = normalizeAirportCode(cells[codeIndex]);
    if (!parsed.code || seen.has(parsed.code)) continue;
    const name = String(cells[nameIndex] || '').trim();
    if (!name) continue;
    const city = cityIndex < 0 ? '' : String(cells[cityIndex] || '').trim();
    seen.add(parsed.code);
    airports.push({ code: parsed.code, name, city });
  }
  return airports;
}

function airportRecord(row) {
  if (!row || typeof row !== 'object') return null;
  const parsed = normalizeAirportCode(row.code || row.iata_code || row.iata);
  if (!parsed.code) return null;
  const name = String(row.name || row.airport || '').trim();
  if (!name) return null;
  const city = String(row.city || row.municipality || '').trim();
  return { code: parsed.code, name, city };
}

async function upsertAirports(AirportModel, rows) {
  const prepared = [];
  const seen = new Set();
  let skipped = 0;
  for (const row of rows || []) {
    const airport = airportRecord(row);
    if (!airport || seen.has(airport.code)) {
      skipped += 1;
      continue;
    }
    seen.add(airport.code);
    prepared.push(airport);
  }
  if (!prepared.length) return { inserted: 0, updated: 0, skipped };

  const existing = await AirportModel.find({
    code: { $in: prepared.map((airport) => airport.code) },
  }).select('code name city').lean();
  const byCode = new Map(existing.map((airport) => [airport.code, airport]));
  const ops = [];
  let inserted = 0;
  let updated = 0;
  const now = new Date();
  for (const airport of prepared) {
    const current = byCode.get(airport.code);
    if (!current) {
      inserted += 1;
      ops.push({
        insertOne: {
          document: {
            code: airport.code,
            name: airport.name,
            city: airport.city,
            updatedAt: now,
          },
        },
      });
      continue;
    }
    if (current.name === airport.name && (current.city || '') === airport.city) continue;
    updated += 1;
    ops.push({
      updateOne: {
        filter: { code: airport.code },
        update: { $set: { name: airport.name, city: airport.city, updatedAt: now } },
      },
    });
  }
  if (ops.length) await AirportModel.bulkWrite(ops, { ordered: false });
  return { inserted, updated, skipped };
}

function airportListVersion(airports) {
  const rows = Array.isArray(airports) ? airports : [];
  let newest = 0;
  for (const airport of rows) {
    const stamp = airport && airport.updatedAt ? new Date(airport.updatedAt).getTime() : 0;
    if (Number.isFinite(stamp) && stamp > newest) newest = stamp;
  }
  return `W/"${rows.length}-${newest}"`;
}

module.exports = {
  normalizeAirportCode,
  splitCodedPlace,
  fillAirportName,
  applyParsedAirportCodes,
  codesInConfirmation,
  airportsFromOurAirportsCsv,
  upsertAirports,
  airportListVersion,
};
