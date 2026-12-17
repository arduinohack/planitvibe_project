const { placementPredecessor } = require('./activityChain');

function text(value) {
  return typeof value === 'string' ? value.trim() : '';
}

function asDate(value) {
  if (value instanceof Date && !Number.isNaN(value.getTime())) return value;
  return null;
}

// A new Ferry starts at duration 0 when the request did not send a duration
// or a different end. A duration the form already learned is kept.
function applyFerryCreateDuration(payload) {
  if (!payload || text(payload.type).toLowerCase() !== 'ferry') return;
  if (typeof payload.durationMinutes === 'number') return;
  const start = asDate(payload.startTime);
  const end = asDate(payload.endTime);
  if (start && end && end.getTime() !== start.getTime()) return;
  if (start) payload.endTime = start;
  payload.durationMinutes = 0;
  payload.duration = 0;
}

// Copies the previous activity's destination Place ID and its display name
// when this Ferry has no origin yet. An activity Place ID is not that field.
async function copyFerryOrigin(payload, planId, placement) {
  if (!payload || text(payload.type).toLowerCase() !== 'ferry') return;
  if (text(payload.originGooglePlaceId) || text(payload.origin)) return;
  const where = placement && typeof placement === 'object' ? placement : {};
  const previous = await placementPredecessor(planId, where);
  if (!previous) return;
  const placeId = text(previous.destinationGooglePlaceId);
  if (!placeId) return;
  payload.originGooglePlaceId = placeId;
  payload.origin = text(previous.destination);
}

module.exports = {
  applyFerryCreateDuration,
  copyFerryOrigin,
};
