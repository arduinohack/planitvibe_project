const mongoose = require('mongoose');
const { v4: uuidv4 } = require('uuid');

const airlineImportSchema = new mongoose.Schema({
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
  collection: 'airlineimports',
  versionKey: false,
});

airlineImportSchema.index({ startedAt: -1 });
airlineImportSchema.index({ status: 1, finishedAt: -1 });

module.exports = mongoose.models.AirlineImport
  || mongoose.model('AirlineImport', airlineImportSchema);
