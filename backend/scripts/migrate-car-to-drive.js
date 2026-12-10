require('dotenv').config({ path: require('path').resolve(__dirname, '../.env') });
const mongoose = require('mongoose');

// One-time migration. Run from backend: node scripts/migrate-car-to-drive.js
// Rewrites activity type car to drive. Safe to run again; other types stay as they are.

async function migrateCarToDrive(db) {
  const result = await db.collection('activities').updateMany(
    { type: 'car' },
    { $set: { type: 'drive' } },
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
    const count = await migrateCarToDrive(mongoose.connection.db);
    console.log(`Updated ${count} activities from car to drive`);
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

module.exports = { migrateCarToDrive };
