require('dotenv').config({ path: require('path').resolve(__dirname, '../.env') });
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');
const { airlinesFromOpenFlights } = require('../utils/airlines');
const {
  OPENFLIGHTS_AIRLINES_URL,
  recordAirlineImport,
} = require('../utils/airlineImport');

// OpenFlights airlines.dat. Re-run to refresh names. Upserts by IATA, then ICAO.
// The API process also runs this about once a week. Both paths log a row.

function rowsFromText(text) {
  return airlinesFromOpenFlights(text);
}

async function readSource(filePath) {
  if (!filePath) {
    const response = await fetch(OPENFLIGHTS_AIRLINES_URL);
    if (!response.ok) {
      throw new Error(`Airline source responded ${response.status}`);
    }
    return response.text();
  }
  return fs.readFileSync(filePath, 'utf8');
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
    const result = await recordAirlineImport({
      source: 'script',
      loadRows: async () => rowsFromText(await readSource(filePath)),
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
    console.error('Airline import failed');
    console.error(err && err.message ? err.message : 'error');
    process.exitCode = 1;
  });
}

module.exports = { OPENFLIGHTS_AIRLINES_URL };
