const mongoose = require('mongoose');
const { v4: uuidv4 } = require('uuid');

const airportImportSchema = new mongoose.Schema({
  _id: { type: String, default: uuidv4 },
  startedAt: { type: Date, required: true },
  finishedAt: { type: Date },
  status: { type: String, enum: ['running', 'ok', 'error'], required: true },
  source: { type: String, enum: ['schedule', 'script'], required: true },
  inserted: { type: Number, default: 0 },
  updated: { type: Number, default: 0 },
  skipped: { type: Number, default: 0 },
  message: { type: String, default: '' },
}, {
  collection: 'airportimports',
  versionKey: false,
});

airportImportSchema.index({ startedAt: -1 });
airportImportSchema.index({ status: 1, finishedAt: -1 });

module.exports = mongoose.models.AirportImport
  || mongoose.model('AirportImport', airportImportSchema);
