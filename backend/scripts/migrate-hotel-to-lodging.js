require('dotenv').config({ path: require('path').resolve(__dirname, '../.env') });
const mongoose = require('mongoose');

// One-time migration. Run from backend: node scripts/migrate-hotel-to-lodging.js
// Rewrites activity type hotel to lodging. Safe to run again; other types stay as they are.

const HOTEL_TYPE = /^\s*hotel\s*$/i;

async function migrateHotelToLodging(db) {
  const result = await db.collection('activities').updateMany(
    { type: { $regex: HOTEL_TYPE } },
    { $set: { type: 'lodging' } },
  );
  return result.modifiedCount;
}

async function run() {
  const uri = process.env.MONGODB_URI;
  if (!uri) {
    console.error('MONGODB_URI is not set');
    process.exitCode = 1;
    return;
  }

  await mongoose.connect(uri);
  try {
    const activities = mongoose.connection.db.collection('activities');
    const count = await migrateHotelToLodging(mongoose.connection.db);
    const left = await activities.countDocuments({ type: { $regex: HOTEL_TYPE } });
    console.log(`Updated ${count} activities from hotel to lodging`);
    console.log(`Remaining hotel activities: ${left}`);
  } finally {
    await mongoose.disconnect();
  }
}

if (require.main === module) {
  run().catch((err) => {
    console.error('Migration failed');
    console.error(err && err.code ? err.code : 'error');
    process.exitCode = 1;
  });
}

module.exports = { migrateHotelToLodging };
