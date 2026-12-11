const mongoose = require('mongoose');

const airlineSchema = new mongoose.Schema({
  key: { type: String, required: true, unique: true },
  iata: { type: String, default: '' },
  icao: { type: String, default: '' },
  name: { type: String, required: true },
  country: { type: String, default: '' },
  active: { type: Boolean, default: false },
}, {
  collection: 'airlines',
  timestamps: { createdAt: false, updatedAt: true },
});

airlineSchema.index({ iata: 1 });
airlineSchema.index({ icao: 1 });

const Airline = mongoose.models.Airline || mongoose.model('Airline', airlineSchema);

module.exports = Airline;
