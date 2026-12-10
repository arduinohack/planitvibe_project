require('dotenv').config({ path: require('path').resolve(__dirname, '../.env') });
const mongoose = require('mongoose');

// One-time migration. Run from backend: node scripts/migrate-train-to-train-ferry.js
// Rewrites activity type train to train_ferry. Safe to run again; other types stay as they are.

async function migrateTrainToTrainFerry(db) {
  const result = await db.collection('activities').updateMany(
    { type: 'train' },
    { $set: { type: 'train_ferry' } },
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
    const count = await migrateTrainToTrainFerry(mongoose.connection.db);
    console.log(`Updated ${count} activities from train to train_ferry`);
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

module.exports = { migrateTrainToTrainFerry };
