const Airport = require('../models/Airport');
const AirportImport = require('../models/AirportImport');
const { airportsFromOurAirportsCsv, upsertAirports } = require('./airports');

// OurAirports data. The API process imports this about once a week.
const OURAIRPORTS_URL = 'https://davidmegginson.github.io/ourairports-data/airports.csv';
const WEEK_MS = 7 * 24 * 60 * 60 * 1000;
const CHECK_MS = 60 * 60 * 1000;

let running = false;

function importSource(value) {
  return value === 'script' ? 'script' : 'schedule';
}

function importIsDue(lastSuccessAt, now = new Date()) {
  if (!lastSuccessAt) return true;
  const finished = new Date(lastSuccessAt).getTime();
  if (!Number.isFinite(finished)) return true;
  return now.getTime() - finished >= WEEK_MS;
}

async function latestSuccessAt() {
  const latest = await AirportImport.findOne({ status: 'ok' })
    .sort({ finishedAt: -1 })
    .select('finishedAt')
    .lean();
  return latest && latest.finishedAt ? latest.finishedAt : null;
}

async function loadOurAirportsRows() {
  const response = await fetch(OURAIRPORTS_URL);
  if (!response.ok) {
    throw new Error(`Airport source responded ${response.status}`);
  }
  return airportsFromOurAirportsCsv(await response.text());
}

// Writes one airportimports row. A thrown load still leaves an error row.
async function recordAirportImport({ source, loadRows }) {
  const run = await AirportImport.create({
    startedAt: new Date(),
    status: 'running',
    source: importSource(source),
    inserted: 0,
    updated: 0,
    skipped: 0,
    message: '',
  });
  try {
    const rows = await loadRows();
    if (!Array.isArray(rows) || rows.length === 0) {
      throw new Error('Airport source had no rows');
    }
    const result = await upsertAirports(Airport, rows);
    run.status = 'ok';
    run.finishedAt = new Date();
    run.inserted = result.inserted;
    run.updated = result.updated;
    run.skipped = result.skipped;
    run.message = '';
    await run.save();
    return result;
  } catch (err) {
    run.status = 'error';
    run.finishedAt = new Date();
    const message = err && err.message ? String(err.message) : 'Airport import failed';
    run.message = message.slice(0, 500);
    await run.save();
    throw err;
  }
}

// Imports when the last success is missing or older than a week.
async function runScheduledAirportImport(loadRows) {
  if (running) return { ran: false, reason: 'running' };
  const lastSuccessAt = await latestSuccessAt();
  if (!importIsDue(lastSuccessAt)) {
    return { ran: false, reason: 'fresh', lastSuccessAt };
  }
  running = true;
  try {
    const result = await recordAirportImport({
      source: 'schedule',
      loadRows: loadRows || loadOurAirportsRows,
    });
    console.log(`Airport import inserted ${result.inserted}, updated ${result.updated}, skipped ${result.skipped}`);
    return { ran: true, ...result };
  } catch (err) {
    console.error('Airport import failed');
    console.error(err && err.message ? err.message : 'error');
    return { ran: true, error: true };
  } finally {
    running = false;
  }
}

function startAirportImport() {
  const run = () => {
    runScheduledAirportImport().catch((err) => {
      console.error('Airport import failed');
      console.error(err && err.message ? err.message : 'error');
    });
  };
  const first = setTimeout(run, 30 * 1000);
  const later = setInterval(run, CHECK_MS);
  if (typeof first.unref === 'function') first.unref();
  if (typeof later.unref === 'function') later.unref();
}

module.exports = {
  OURAIRPORTS_URL,
  WEEK_MS,
  importIsDue,
  latestSuccessAt,
  recordAirportImport,
  runScheduledAirportImport,
  startAirportImport,
};
