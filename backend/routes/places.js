const express = require('express');
const router = express.Router();
const authMiddleware = require('../middleware/auth');
const Plan = require('../models/Plan');
const PlanUser = require('../models/PlanUser');
const { canonicalMembershipRole } = require('../middleware/roleCheck');
const { getAiClient } = require('../utils/aiProvider');
const { INSUFFICIENT_MESSAGE } = require('../utils/aiCredits');
const { searchPlaces, selectPlace } = require('../utils/placeAutocomplete');
const { ferryTransitDuration } = require('../utils/ferryRoute');

async function callerMaySearchPlaces(callerId) {
  if (!callerId) return false;
  const id = String(callerId);
  const owned = await Plan.exists({ ownerId: id });
  if (owned) return true;
  const rows = await PlanUser.find({ userId: id }).select('role').lean();
  return rows.some((row) => {
    const role = canonicalMembershipRole(row.role);
    return role === 'Owner' || role === 'Collaborator';
  });
}

// GET /api/places/autocomplete?q=
// Owner or Collaborator. Text Search Pro while the balance is above zero,
// IDs Only at zero. Does not deduct credits or write AiUsage.
router.get('/autocomplete', authMiddleware, async (req, res) => {
  try {
    const callerId = req.user.userId || req.user.id;
    const allowed = await callerMaySearchPlaces(callerId);
    if (!allowed) {
      return res.status(403).json({
        message: 'Only Owner or Collaborator can search places',
      });
    }
    const raw = req.query && req.query.q;
    const query = Array.isArray(raw) ? raw[0] : raw;
    const aiClient = await getAiClient(req.user);
    const result = await searchPlaces(query, { userId: callerId, aiClient });
    if (result.status !== 200) {
      return res.status(result.status).json({ message: result.msg });
    }
    if (result.idOnly) {
      return res.json({
        places: result.places,
        message: INSUFFICIENT_MESSAGE,
      });
    }
    return res.json(result.places);
  } catch (err) {
    console.error('Place autocomplete error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

// POST /api/places/select. Owner or Collaborator. Charges 0.5 on selection.
router.post('/select', authMiddleware, async (req, res) => {
  try {
    const callerId = req.user.userId || req.user.id;
    const allowed = await callerMaySearchPlaces(callerId);
    if (!allowed) {
      return res.status(403).json({
        message: 'Only Owner or Collaborator can select a place',
      });
    }
    const body = req.body && typeof req.body === 'object' && !Array.isArray(req.body)
      ? req.body
      : {};
    const aiClient = await getAiClient(req.user);
    const result = await selectPlace({
      userId: callerId,
      googlePlaceId: body.googlePlaceId,
      query: body.query,
      aiClient,
    });
    if (result.status !== 200) {
      return res.status(result.status).json({ message: result.msg });
    }
    return res.json({ ok: true });
  } catch (err) {
    console.error('Place select error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

// POST /api/places/ferry-duration. Owner or Collaborator.
// A usable ferry duration deducts 0.5. No route or an error does not.
router.post('/ferry-duration', authMiddleware, async (req, res) => {
  try {
    const callerId = req.user.userId || req.user.id;
    const allowed = await callerMaySearchPlaces(callerId);
    if (!allowed) {
      return res.status(403).json({
        message: 'Only Owner or Collaborator can look up a ferry duration',
      });
    }
    const body = req.body && typeof req.body === 'object' && !Array.isArray(req.body)
      ? req.body
      : {};
    const aiClient = await getAiClient(req.user);
    const result = await ferryTransitDuration({
      userId: callerId,
      originPlaceId: body.originGooglePlaceId,
      destinationPlaceId: body.destinationGooglePlaceId,
      departureTime: body.departureTime,
      aiClient,
    });
    if (result.status !== 200) {
      return res.status(result.status).json({ message: result.msg });
    }
    return res.json({
      durationMinutes: result.durationMinutes,
      noRoute: result.noRoute === true,
    });
  } catch (err) {
    console.error('Ferry duration error:', err);
    return res.status(500).json({ message: 'Server error' });
  }
});

module.exports = router;
