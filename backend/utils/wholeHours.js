// A whole number of hours, or null when the caller sent null or ''.
// Missing key is not present. Anything else is invalid.
function wholeHoursField(body, key) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    return { present: false };
  }
  if (!Object.prototype.hasOwnProperty.call(body, key)) return { present: false };
  const value = body[key];
  if (value == null || value === '') return { present: true, value: null };
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 0) {
    return { present: true, invalid: true };
  }
  return { present: true, value };
}

module.exports = { wholeHoursField };
