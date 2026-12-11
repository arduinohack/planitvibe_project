function blank(value) {
  const text = String(value == null ? '' : value).trim();
  if (!text || text === '\\N' || text === '-' || text.toUpperCase() === 'N/A') return '';
  return text;
}

function iataCode(value) {
  const text = blank(value).toUpperCase();
  return /^[A-Z0-9]{2}$/.test(text) ? text : '';
}

function icaoCode(value) {
  const text = blank(value).toUpperCase();
  return /^[A-Z]{3}$/.test(text) ? text : '';
}

// Empty stays empty. dl 1234 and UAL456 are kept. Other text is rejected.
function normalizeFlightNumber(value) {
  if (value == null || value === '') return { number: '' };
  if (typeof value !== 'string') return { error: 'Flight number must look like DL1234' };
  const number = value.trim().toUpperCase().replace(/[\s-]+/g, '');
  if (!number) return { number: '' };
  const iata = /^[A-Z0-9]{2}\d{1,4}[A-Z]?$/;
  const icao = /^[A-Z]{3}\d{1,4}[A-Z]?$/;
  if (!iata.test(number) && !icao.test(number)) {
    return { error: 'Flight number must look like DL1234' };
  }
  return { number };
}

function parseDat(text) {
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

function airlineRecord(cells) {
  if (!Array.isArray(cells) || cells.length < 8) return null;
  const name = blank(cells[1]);
  const iata = iataCode(cells[3]);
  const icao = icaoCode(cells[4]);
  if (!name || (!iata && !icao)) return null;
  return {
    key: iata ? `iata:${iata}` : `icao:${icao}`,
    iata,
    icao,
    name,
    country: blank(cells[6]),
    active: blank(cells[7]).toUpperCase() === 'Y',
  };
}

function preferAirline(current, next) {
  if (next.active !== current.active) return next.active ? next : current;
  const nextCodes = (next.iata ? 1 : 0) + (next.icao ? 1 : 0);
  const currentCodes = (current.iata ? 1 : 0) + (current.icao ? 1 : 0);
  if (nextCodes !== currentCodes) return nextCodes > currentCodes ? next : current;
  return next;
}

// OpenFlights airlines.dat. Rows without an IATA or ICAO code are skipped.
// A repeated code keeps the active airline.
function airlinesFromOpenFlights(text) {
  const table = parseDat(text);
  const byKey = new Map();
  for (const cells of table) {
    if (String(cells[0] || '').trim() === 'Airline ID') continue;
    const record = airlineRecord(cells);
    if (!record) continue;
    const current = byKey.get(record.key);
    byKey.set(record.key, current ? preferAirline(current, record) : record);
  }
  return [...byKey.values()];
}

function airlineFromRow(row) {
  if (!row || typeof row !== 'object') return null;
  const iata = iataCode(row.iata);
  const icao = icaoCode(row.icao);
  const name = blank(row.name);
  if (!name || (!iata && !icao)) return null;
  return {
    key: iata ? `iata:${iata}` : `icao:${icao}`,
    iata,
    icao,
    name,
    country: blank(row.country),
    active: row.active === true || String(row.active || '').toUpperCase() === 'Y',
  };
}

async function upsertAirlines(AirlineModel, rows) {
  const list = Array.isArray(rows) ? rows : [];
  const byKey = new Map();
  let skipped = 0;
  for (const row of list) {
    const record = airlineFromRow(row);
    if (!record) {
      skipped += 1;
      continue;
    }
    const current = byKey.get(record.key);
    if (current) skipped += 1;
    byKey.set(record.key, current ? preferAirline(current, record) : record);
  }
  const prepared = [...byKey.values()];
  if (!prepared.length) return { inserted: 0, updated: 0, skipped };
  const existing = await AirlineModel.find({
    key: { $in: prepared.map((airline) => airline.key) },
  }).select('key iata icao name country active').lean();
  const stored = new Map(existing.map((airline) => [airline.key, airline]));
  const ops = [];
  let inserted = 0;
  let updated = 0;
  const now = new Date();
  for (const airline of prepared) {
    const current = stored.get(airline.key);
    if (!current) {
      inserted += 1;
      ops.push({
        insertOne: {
          document: { ...airline, updatedAt: now },
        },
      });
      continue;
    }
    const same = current.iata === airline.iata
      && (current.icao || '') === airline.icao
      && current.name === airline.name
      && (current.country || '') === airline.country
      && current.active === airline.active;
    if (same) continue;
    updated += 1;
    ops.push({
      updateOne: {
        filter: { key: airline.key },
        update: {
          $set: {
            iata: airline.iata,
            icao: airline.icao,
            name: airline.name,
            country: airline.country,
            active: airline.active,
            updatedAt: now,
          },
        },
      },
    });
  }
  if (ops.length) await AirlineModel.bulkWrite(ops, { ordered: false });
  return { inserted, updated, skipped };
}

function namedAirline(rows, test) {
  const matches = [];
  for (const row of rows) {
    if (row && test(row)) matches.push(row);
  }
  if (!matches.length) return '';
  const active = matches.find((row) => row.active === true);
  const chosen = active || matches[0];
  return chosen && typeof chosen.name === 'string' ? chosen.name.trim() : '';
}

// DL1234 uses the IATA designator. UAL456 uses the ICAO designator.
function airlineNameForFlight(airlines, flightNumber) {
  const parsed = normalizeFlightNumber(flightNumber);
  if (parsed.error || !parsed.number) return '';
  const rows = Array.isArray(airlines) ? airlines : [];
  const icao = parsed.number.match(/^([A-Z]{3})\d/);
  if (icao) {
    const name = namedAirline(rows, (row) => row.icao === icao[1]);
    if (name) return name;
  }
  const iata = parsed.number.match(/^([A-Z0-9]{2})\d/);
  if (iata) {
    const name = namedAirline(rows, (row) => row.iata === iata[1]);
    if (name) return name;
  }
  return '';
}

function airlineListVersion(airlines) {
  const rows = Array.isArray(airlines) ? airlines : [];
  let newest = 0;
  for (const airline of rows) {
    const stamp = airline && airline.updatedAt ? new Date(airline.updatedAt).getTime() : 0;
    if (Number.isFinite(stamp) && stamp > newest) newest = stamp;
  }
  return `W/"${rows.length}-${newest}"`;
}

module.exports = {
  normalizeFlightNumber,
  airlinesFromOpenFlights,
  upsertAirlines,
  airlineNameForFlight,
  airlineListVersion,
};
