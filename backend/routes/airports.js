const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const Airport = require('../models/Airport');
const { airportListVersion } = require('../utils/airports');

// GET /api/airports
// The full list. Clients filter it locally. If-None-Match returns 304.
router.get('/', authMiddleware, async (req, res) => {
  try {
    const rows = await Airport.find({})
      .select('code name city updatedAt')
      .sort({ code: 1 })
      .lean();
    const version = airportListVersion(rows);
    res.set('ETag', version);
    const offered = req.get('If-None-Match');
    if (offered && offered.trim() === version) return res.status(304).end();
    return res.json({
      version,
      airports: rows.map((airport) => ({
        code: airport.code,
        name: airport.name,
        city: airport.city || '',
      })),
    });
  } catch (err) {
    console.error('Airport list error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

module.exports = router;
