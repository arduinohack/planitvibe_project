const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const { Event } = require('../models/Event');
const { migrateHotelToLodging } = require('../scripts/migrate-hotel-to-lodging');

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

describe('migrate hotel to lodging', () => {
  test('updates hotel activities once and leaves other types', async () => {
    const activities = mongoose.connection.collection('activities');
    await activities.insertMany([
      { _id: 'hotel-1', name: 'Inn', type: 'hotel', planId: 'p', ownerId: 'u' },
      { _id: 'hotel-2', name: 'Capital', type: 'Hotel', planId: 'p', ownerId: 'u' },
      { _id: 'hotel-3', name: 'Padded', type: ' hotel ', planId: 'p', ownerId: 'u' },
      { _id: 'lodging-1', name: 'Already', type: 'lodging', planId: 'p', ownerId: 'u' },
      { _id: 'dining-1', name: 'Dinner', type: 'dining', planId: 'p', ownerId: 'u' },
    ]);

    const count = await migrateHotelToLodging(mongoose.connection.db);
    expect(count).toBe(3);
    expect(await activities.countDocuments({ type: { $regex: /^\s*hotel\s*$/i } })).toBe(0);
    expect(await activities.countDocuments({ type: 'lodging' })).toBe(4);
    expect(await activities.findOne({ _id: 'dining-1' })).toMatchObject({ type: 'dining' });
    expect(await migrateHotelToLodging(mongoose.connection.db)).toBe(0);
  });

  test('lodging can be saved and hotel cannot', async () => {
    const saved = await Event.create({
      _id: 'saved-lodging',
      name: 'Inn',
      type: 'lodging',
      planId: 'p',
      ownerId: 'u',
    });
    expect(saved.type).toBe('lodging');

    const unknown = await Event.create({
      _id: 'saved-balloon',
      name: 'Balloon',
      type: 'balloon',
      planId: 'p',
      ownerId: 'u',
    });
    expect(unknown.type).toBe('balloon');

    await expect(Event.create({
      _id: 'saved-hotel',
      name: 'Old',
      type: 'hotel',
      planId: 'p',
      ownerId: 'u',
    })).rejects.toThrow(/hotel is no longer valid/);

    await expect(Event.create({
      _id: 'saved-hotel-capital',
      name: 'Old',
      type: 'Hotel',
      planId: 'p',
      ownerId: 'u',
    })).rejects.toThrow(/hotel is no longer valid/);
  });
});
