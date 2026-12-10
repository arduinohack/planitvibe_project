const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const { Event } = require('../models/Event');
const { migrateCarToDrive } = require('../scripts/migrate-car-to-drive');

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

describe('migrate car to drive', () => {
  test('updates exact car activities once and leaves other types', async () => {
    const activities = mongoose.connection.collection('activities');
    await activities.insertMany([
      { _id: 'car-1', name: 'To the airport', type: 'car', planId: 'p', ownerId: 'u' },
      { _id: 'car-2', name: 'Home', type: 'car', planId: 'p', ownerId: 'u' },
      { _id: 'drive-1', name: 'Already', type: 'drive', planId: 'p', ownerId: 'u' },
      { _id: 'service-1', name: 'Service', type: 'car_service', planId: 'p', ownerId: 'u' },
      { _id: 'other-1', name: 'Balloon', type: 'balloon', planId: 'p', ownerId: 'u' },
    ]);

    const count = await migrateCarToDrive(mongoose.connection.db);
    expect(count).toBe(2);
    expect(await activities.countDocuments({ type: 'car' })).toBe(0);
    expect(await activities.countDocuments({ type: 'drive' })).toBe(3);
    expect(await activities.findOne({ _id: 'service-1' })).toMatchObject({ type: 'car_service' });
    expect(await activities.findOne({ _id: 'other-1' })).toMatchObject({ type: 'balloon' });
    expect(await migrateCarToDrive(mongoose.connection.db)).toBe(0);
  });

  test('drive can be saved and car cannot', async () => {
    const saved = await Event.create({
      _id: 'saved-drive',
      name: 'Drive',
      type: 'drive',
      planId: 'p',
      ownerId: 'u',
    });
    expect(saved.type).toBe('drive');

    const unknown = await Event.create({
      _id: 'saved-balloon',
      name: 'Balloon',
      type: 'balloon',
      planId: 'p',
      ownerId: 'u',
    });
    expect(unknown.type).toBe('balloon');

    await expect(Event.create({
      _id: 'saved-car',
      name: 'Old',
      type: 'car',
      planId: 'p',
      ownerId: 'u',
    })).rejects.toThrow(/car is no longer valid/);
  });
});
