const mongoose = require('mongoose');

// Open-Meteo rows and geocoded place points. expiresAt is the cache deadline.
const weatherCacheSchema = new mongoose.Schema({
  key: { type: String, required: true, unique: true },
  feelsLikeC: Number,
  weatherCode: Number,
  windSpeed: Number,
  windGust: Number,
  sunrise: String,
  sunset: String,
  lat: Number,
  lng: Number,
  expiresAt: { type: Date, required: true },
});

weatherCacheSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });

module.exports = mongoose.models.WeatherCache
  || mongoose.model('WeatherCache', weatherCacheSchema);
