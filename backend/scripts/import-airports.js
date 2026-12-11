require('dotenv').config({ path: require('path').resolve(__dirname, '../.env') });
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');
const Airport = require('../models/Airport');
const { airportsFromOurAirportsCsv, upsertAirports } = require('../utils/airports');
const { OURAIRPORTS_URL, recordAirportImport } = require('../utils/airportImport');

// OurAirports data. Re-run to refresh names or add airports. Upserts by IATA code.
// The API process also runs this about once a week. Both paths log a row.

function rowsFromText(text, extension) {
  if (extension === '.json') {
    const parsed = JSON.parse(text);
    if (Array.isArray(parsed)) return parsed;
    if (parsed && Array.isArray(parsed.airports)) return parsed.airports;
    return [];
  }
  return airportsFromOurAirportsCsv(text);
}

async function readSource(filePath) {
  if (!filePath) {
    const response = await fetch(OURAIRPORTS_URL);
    if (!response.ok) {
      throw new Error(`Airport source responded ${response.status}`);
    }
    return { text: await response.text(), extension: '.csv' };
  }
  const text = fs.readFileSync(filePath, 'utf8');
  return { text, extension: path.extname(filePath).toLowerCase() };
}

async function importAirportFile(filePath) {
  const source = await readSource(filePath);
  const rows = rowsFromText(source.text, source.extension);
  return upsertAirports(Airport, rows);
}

async function run() {
  const uri = process.env.MONGODB_URI;
  if (!uri) {
    console.error('MONGODB_URI is not set');
    process.exitCode = 1;
    return;
  }
  const filePath = process.argv[2] ? path.resolve(process.argv[2]) : '';
  await mongoose.connect(uri);
  try {
    const result = await recordAirportImport({
      source: 'script',
      loadRows: async () => {
        const source = await readSource(filePath);
        return rowsFromText(source.text, source.extension);
      },
    });
    console.log(`Inserted ${result.inserted}`);
    console.log(`Updated ${result.updated}`);
    console.log(`Skipped ${result.skipped}`);
  } finally {
    await mongoose.disconnect();
  }
}

if (require.main === module) {
  run().catch((err) => {
    console.error('Airport import failed');
    console.error(err && err.message ? err.message : 'error');
    process.exitCode = 1;
  });
}

module.exports = { importAirportFile, OURAIRPORTS_URL };
