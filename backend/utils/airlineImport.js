const Airline = require('../models/Airline');
const AirlineImport = require('../models/AirlineImport');
const { airlinesFromOpenFlights, upsertAirlines } = require('./airlines');

// OpenFlights airlines.dat. The API process imports this about once a week.
const OPENFLIGHTS_AIRLINES_URL = 'https://raw.githubusercontent.com/jpatokal/openflights/master/data/airlines.dat';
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
  const latest = await AirlineImport.findOne({ status: 'ok' })
    .sort({ finishedAt: -1 })
    .select('finishedAt')
    .lean();
  return latest && latest.finishedAt ? latest.finishedAt : null;
}

async function loadOpenFlightsRows() {
  const response = await fetch(OPENFLIGHTS_AIRLINES_URL);
  if (!response.ok) {
    throw new Error(`Airline source responded ${response.status}`);
  }
  return airlinesFromOpenFlights(await response.text());
}

async function recordAirlineImport({ source, loadRows }) {
  const run = await AirlineImport.create({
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
      throw new Error('Airline source had no rows');
    }
    const result = await upsertAirlines(Airline, rows);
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
    const message = err && err.message ? String(err.message) : 'Airline import failed';
    run.message = message.slice(0, 500);
    await run.save();
    throw err;
  }
}

async function runScheduledAirlineImport(loadRows) {
  if (running) return { ran: false, reason: 'running' };
  const lastSuccessAt = await latestSuccessAt();
  if (!importIsDue(lastSuccessAt)) {
    return { ran: false, reason: 'fresh', lastSuccessAt };
  }
  running = true;
  try {
    const result = await recordAirlineImport({
      source: 'schedule',
      loadRows: loadRows || loadOpenFlightsRows,
    });
    console.log(`Airline import inserted ${result.inserted}, updated ${result.updated}, skipped ${result.skipped}`);
    return { ran: true, ...result };
  } catch (err) {
    console.error('Airline import failed');
    console.error(err && err.message ? err.message : 'error');
    return { ran: true, error: true };
  } finally {
    running = false;
  }
}

function startAirlineImport() {
  const run = () => {
    runScheduledAirlineImport().catch((err) => {
      console.error('Airline import failed');
      console.error(err && err.message ? err.message : 'error');
    });
  };
  const first = setTimeout(run, 30 * 1000);
  const later = setInterval(run, CHECK_MS);
  if (typeof first.unref === 'function') first.unref();
  if (typeof later.unref === 'function') later.unref();
}

module.exports = {
  OPENFLIGHTS_AIRLINES_URL,
  WEEK_MS,
  importIsDue,
  recordAirlineImport,
  runScheduledAirlineImport,
  startAirlineImport,
};
