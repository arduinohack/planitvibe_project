const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const Airline = require('../models/Airline');
const { airlineListVersion } = require('../utils/airlines');

// GET /api/airlines
// The full list. Clients look up a flight number locally. If-None-Match returns 304.
router.get('/', authMiddleware, async (req, res) => {
  try {
    const rows = await Airline.find({})
      .select('iata icao name country active updatedAt')
      .sort({ name: 1, iata: 1 })
      .lean();
    const version = airlineListVersion(rows);
    res.set('ETag', version);
    const offered = req.get('If-None-Match');
    if (offered && offered.trim() === version) return res.status(304).end();
    return res.json({
      version,
      airlines: rows.map((airline) => ({
        iata: airline.iata || '',
        icao: airline.icao || '',
        name: airline.name,
        country: airline.country || '',
        active: airline.active === true,
      })),
    });
  } catch (err) {
    console.error('Airline list error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

module.exports = router;
