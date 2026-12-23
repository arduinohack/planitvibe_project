const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const { Event } = require('../models/Event');
const { migrateTrainFerryToTrain } = require('../scripts/migrate-train-ferry-to-train');

jest.setTimeout(30000);

let mongo;

beforeAll(async () => {
  mongo = await MongoMemoryServer.create();
  await mongoose.connect(mongo.getUri());
});

afterAll(async () => {
  await mongoose.disconnect();
  if (mongo) await mongo.stop();
});

describe('migrate train_ferry to train', () => {
  test('updates train_ferry activities and related data once and leaves ferry', async () => {
    const db = mongoose.connection.db;
    const activities = db.collection('activities');
    await activities.insertMany([
      { _id: 'rail-1', name: 'To Boston', type: 'train_ferry', planId: 'p', ownerId: 'u' },
      { _id: 'rail-2', name: 'Home', type: 'train_ferry', planId: 'p', ownerId: 'u' },
      { _id: 'train-1', name: 'Already', type: 'train', planId: 'p', ownerId: 'u' },
      { _id: 'ferry-1', name: 'Crossing', type: 'ferry', planId: 'p', ownerId: 'u' },
      { _id: 'boat-1', name: 'Harbor', type: 'boating', planId: 'p', ownerId: 'u' },
      { _id: 'flight-1', name: 'AA 100', type: 'flight', planId: 'p', ownerId: 'u' },
    ]);
    await db.collection('activityrevisions').insertMany([
      { _id: 'rev-1', activityId: 'rail-1', snapshot: { type: 'train_ferry', name: 'To Boston' } },
      { _id: 'rev-2', activityId: 'ferry-1', snapshot: { type: 'ferry', name: 'Crossing' } },
    ]);
    await db.collection('templates').insertOne({
      _id: 'tpl-1',
      activities: [
        { name: 'Rail', type: 'train_ferry' },
        { name: 'Ferry', type: 'ferry' },
      ],
    });
    await db.collection('publishedTemplates').insertOne({
      _id: 'pub-1',
      activities: [
        { name: 'Rail', type: 'train_ferry' },
        { name: 'Boat', type: 'boating' },
      ],
    });

    const count = await migrateTrainFerryToTrain(db);
    expect(count).toEqual({
      activities: 2,
      revisions: 1,
      templates: 1,
      published: 1,
    });
    expect(await activities.countDocuments({ type: 'train_ferry' })).toBe(0);
    expect(await activities.countDocuments({ type: 'train' })).toBe(3);
    expect(await activities.findOne({ _id: 'ferry-1' })).toMatchObject({ type: 'ferry' });
    expect(await activities.findOne({ _id: 'boat-1' })).toMatchObject({ type: 'boating' });
    expect(await activities.findOne({ _id: 'flight-1' })).toMatchObject({ type: 'flight' });
    expect(await db.collection('activityrevisions').findOne({ _id: 'rev-1' }))
      .toMatchObject({ snapshot: { type: 'train' } });
    expect(await db.collection('activityrevisions').findOne({ _id: 'rev-2' }))
      .toMatchObject({ snapshot: { type: 'ferry' } });
    expect((await db.collection('templates').findOne({ _id: 'tpl-1' })).activities)
      .toEqual([
        { name: 'Rail', type: 'train' },
        { name: 'Ferry', type: 'ferry' },
      ]);
    expect((await db.collection('publishedTemplates').findOne({ _id: 'pub-1' })).activities)
      .toEqual([
        { name: 'Rail', type: 'train' },
        { name: 'Boat', type: 'boating' },
      ]);
    expect(await migrateTrainFerryToTrain(db)).toEqual({
      activities: 0,
      revisions: 0,
      templates: 0,
      published: 0,
    });
  });

  test('train can be saved and a train_ferry write is stored as train', async () => {
    const saved = await Event.create({
      _id: 'saved-train',
      name: 'Train',
      type: 'train',
      planId: 'p',
      ownerId: 'u',
    });
    expect(saved.type).toBe('train');

    const aliased = await Event.create({
      _id: 'saved-alias',
      name: 'Old',
      type: 'train_ferry',
      planId: 'p',
      ownerId: 'u',
    });
    expect(aliased.type).toBe('train');

    const ferry = await Event.create({
      _id: 'saved-ferry',
      name: 'Ferry',
      type: 'ferry',
      planId: 'p',
      ownerId: 'u',
    });
    expect(ferry.type).toBe('ferry');
  });
});
