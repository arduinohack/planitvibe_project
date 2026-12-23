const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const { Event } = require('../models/Event');
const { migrateTrainToTrainFerry } = require('../scripts/migrate-train-to-train-ferry');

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

describe('migrate train to train_ferry', () => {
  test('updates exact train activities once and leaves other types', async () => {
    const activities = mongoose.connection.collection('activities');
    await activities.insertMany([
      { _id: 'train-1', name: 'To Boston', type: 'train', planId: 'p', ownerId: 'u' },
      { _id: 'train-2', name: 'Ferry home', type: 'train', planId: 'p', ownerId: 'u' },
      { _id: 'ferry-1', name: 'Already', type: 'train_ferry', planId: 'p', ownerId: 'u' },
      { _id: 'shuttle-1', name: 'Shuttle', type: 'shuttle', planId: 'p', ownerId: 'u' },
      { _id: 'other-1', name: 'Balloon', type: 'balloon', planId: 'p', ownerId: 'u' },
    ]);

    const count = await migrateTrainToTrainFerry(mongoose.connection.db);
    expect(count).toBe(2);
    expect(await activities.countDocuments({ type: 'train' })).toBe(0);
    expect(await activities.countDocuments({ type: 'train_ferry' })).toBe(3);
    expect(await activities.findOne({ _id: 'shuttle-1' })).toMatchObject({ type: 'shuttle' });
    expect(await activities.findOne({ _id: 'other-1' })).toMatchObject({ type: 'balloon' });
    expect(await migrateTrainToTrainFerry(mongoose.connection.db)).toBe(0);
  });

  test('train can be saved and train_ferry is stored as train', async () => {
    const saved = await Event.create({
      _id: 'saved-train',
      name: 'Train',
      type: 'train',
      planId: 'p',
      ownerId: 'u',
    });
    expect(saved.type).toBe('train');

    const aliased = await Event.create({
      _id: 'saved-train-ferry',
      name: 'Old',
      type: 'train_ferry',
      planId: 'p',
      ownerId: 'u',
    });
    expect(aliased.type).toBe('train');
  });
});
