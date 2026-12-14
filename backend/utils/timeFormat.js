const User = require('../models/User');

function timeFormatField(body) {
  if (!body || typeof body !== 'object' || !Object.prototype.hasOwnProperty.call(body, 'timeFormat')) {
    return { present: false, invalid: false, value: '' };
  }
  const raw = body.timeFormat;
  const value = typeof raw === 'string' ? raw.trim() : '';
  if (value !== '12' && value !== '24') {
    return { present: true, invalid: true, value: '' };
  }
  return { present: true, invalid: false, value };
}

function timeFormatOr12(value) {
  return value === '24' ? '24' : '12';
}

async function creatorTimeFormat(userId) {
  if (!userId) return '12';
  const user = await User.findById(userId).select('timeFormat').lean();
  if (!user) return '12';
  return timeFormatOr12(user.timeFormat);
}

module.exports = {
  timeFormatField,
  timeFormatOr12,
  creatorTimeFormat,
};
