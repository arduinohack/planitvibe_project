const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const Airport = require('../models/Airport');
const PlanUser = require('../models/PlanUser');
const { airportListVersion, normalizeAirportCode } = require('../utils/airports');

const AIRPORT_EDITOR_ROLES = [
  'Owner',
  'Collaborator',
  'VibeCoordinator',
  'coordinator',
  'VibePlanner',
  'planner',
];

function airportJson(airport) {
  const row = {
    code: airport.code,
    name: airport.name,
    city: airport.city || '',
  };
  const placeId = String(airport.googlePlaceId || '').trim();
  if (placeId) row.googlePlaceId = placeId;
  return row;
}

// Owner or Collaborator on at least one plan. Guests cannot write the master list.
async function requireAirportEditor(req, res, next) {
  try {
    const userId = String(req.user.userId || req.user.id || '');
    const membership = await PlanUser.findOne({
      userId,
      role: { $in: AIRPORT_EDITOR_ROLES },
    }).select('_id').lean();
    if (!membership) {
      return res.status(403).json({ message: 'Access denied: insufficient plan role' });
    }
    return next();
  } catch (err) {
    console.error('Airport place role error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
}

// GET /api/airports
// The full list. Clients filter it locally. If-None-Match returns 304.
router.get('/', authMiddleware, async (req, res) => {
  try {
    const rows = await Airport.find({})
      .select('code name city googlePlaceId updatedAt')
      .sort({ code: 1 })
      .lean();
    const version = airportListVersion(rows);
    res.set('ETag', version);
    const offered = req.get('If-None-Match');
    if (offered && offered.trim() === version) return res.status(304).end();
    return res.json({
      version,
      airports: rows.map(airportJson),
    });
  } catch (err) {
    console.error('Airport list error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

// PUT /api/airports/:code
// Stores a Google Place ID on the shared airport. Name and city stay as imported.
router.put('/:code', authMiddleware, requireAirportEditor, async (req, res) => {
  try {
    const parsed = normalizeAirportCode(req.params.code);
    if (!parsed.code) {
      return res.status(400).json({
        message: parsed.error || 'Airport code must be 3 letters',
      });
    }
    const rawPlace = req.body ? req.body.googlePlaceId : null;
    const placeId = typeof rawPlace === 'string' ? rawPlace.trim() : '';
    if (!placeId || placeId.length > 512) {
      return res.status(400).json({ message: 'Enter a Place ID' });
    }
    const updated = await Airport.findOneAndUpdate(
      { code: parsed.code },
      { $set: { googlePlaceId: placeId, updatedAt: new Date() } },
      { new: true },
    ).lean();
    if (!updated) {
      return res.status(404).json({ message: 'Airport was not found' });
    }
    return res.json(airportJson(updated));
  } catch (err) {
    console.error('Airport place error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

module.exports = router;
