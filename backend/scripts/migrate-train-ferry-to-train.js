require('dotenv').config({ path: require('path').resolve(__dirname, '../.env') });
const mongoose = require('mongoose');

// One-time migration. Run from backend: node scripts/migrate-train-ferry-to-train.js
// Rewrites activity type train_ferry to train. Safe to run again; other types stay as they are.

async function rewriteEmbeddedTypes(db, collectionName) {
  const rows = await db.collection(collectionName).find({
    'activities.type': 'train_ferry',
  }).project({ activities: 1 }).toArray();
  let updated = 0;
  for (const row of rows) {
    const activities = Array.isArray(row.activities) ? row.activities : [];
    let changed = false;
    const next = activities.map((activity) => {
      if (!activity || activity.type !== 'train_ferry') return activity;
      changed = true;
      return { ...activity, type: 'train' };
    });
    if (!changed) continue;
    await db.collection(collectionName).updateOne(
      { _id: row._id },
      { $set: { activities: next } },
    );
    updated += 1;
  }
  return updated;
}

async function migrateTrainFerryToTrain(db) {
  const activities = await db.collection('activities').updateMany(
    { type: 'train_ferry' },
    { $set: { type: 'train' } },
  );
  const revisions = await db.collection('activityrevisions').updateMany(
    { 'snapshot.type': 'train_ferry' },
    { $set: { 'snapshot.type': 'train' } },
  );
  const templates = await rewriteEmbeddedTypes(db, 'templates');
  const published = await rewriteEmbeddedTypes(db, 'publishedTemplates');
  return {
    activities: activities.modifiedCount,
    revisions: revisions.modifiedCount,
    templates,
    published,
  };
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
    const count = await migrateTrainFerryToTrain(mongoose.connection.db);
    console.log(`Updated ${count.activities} activities from train_ferry to train`);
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

module.exports = { migrateTrainFerryToTrain };
