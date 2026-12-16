const mongoose = require('mongoose');

const airportSchema = new mongoose.Schema({
  code: { type: String, required: true, unique: true },
  name: { type: String, required: true },
  city: { type: String, default: '' },
  googlePlaceId: { type: String, default: '' },
}, {
  collection: 'airports',
  timestamps: { createdAt: false, updatedAt: true },
});

const Airport = mongoose.models.Airport || mongoose.model('Airport', airportSchema);

module.exports = Airport;
