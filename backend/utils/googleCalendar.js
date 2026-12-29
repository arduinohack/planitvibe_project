const crypto = require('crypto');
const axios = require('axios');
const jwt = require('jsonwebtoken');
const User = require('../models/User');
const { webBaseUrl } = require('./webBase');

const FREEBUSY_SCOPE = 'https://www.googleapis.com/auth/calendar.freebusy';
const AUTH_URL = 'https://accounts.google.com/o/oauth2/v2/auth';
const TOKEN_URL = 'https://oauth2.googleapis.com/token';
const REVOKE_URL = 'https://oauth2.googleapis.com/revoke';
const FREEBUSY_URL = 'https://www.googleapis.com/calendar/v3/freeBusy';
const STATE_PURPOSE = 'google-calendar-oauth';
const MIN_SECRET_BYTES = 32;
const ENCRYPTION_MESSAGE = 'Calendar token encryption is not configured';
const CONFIG_MESSAGE = 'Google Calendar is not configured';
const ALLOWED_SCOPES = new Set([FREEBUSY_SCOPE]);

function clientId() {
  const value = process.env.GOOGLE_CALENDAR_CLIENT_ID;
  return typeof value === 'string' ? value.trim() : '';
}

function clientSecret() {
  const value = process.env.GOOGLE_CALENDAR_CLIENT_SECRET;
  return typeof value === 'string' ? value.trim() : '';
}

function redirectUri() {
  const configured = process.env.GOOGLE_CALENDAR_REDIRECT_URI;
  if (typeof configured === 'string' && configured.trim()) {
    return configured.trim();
  }
  return `${webBaseUrl()}/api/google-calendar/callback`;
}

function oauthConfigured() {
  return Boolean(clientId() && clientSecret() && redirectUri());
}

function encryptionSecret() {
  const secret = process.env.AI_KEY_ENCRYPTION_SECRET;
  if (typeof secret !== 'string') return null;
  if (Buffer.byteLength(secret, 'utf8') < MIN_SECRET_BYTES) return null;
  return crypto.createHash('sha256').update(secret, 'utf8').digest();
}

function encryptionConfigured() {
  return encryptionSecret() !== null;
}

function encryptRefreshToken(plain) {
  const key = encryptionSecret();
  if (!key) {
    const error = new Error(ENCRYPTION_MESSAGE);
    error.status = 500;
    throw error;
  }
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  const ciphertext = Buffer.concat([
    cipher.update(String(plain), 'utf8'),
    cipher.final(),
  ]);
  const tag = cipher.getAuthTag();
  return [
    iv.toString('base64url'),
    tag.toString('base64url'),
    ciphertext.toString('base64url'),
  ].join('.');
}

function decryptRefreshToken(stored) {
  const key = encryptionSecret();
  if (!key || typeof stored !== 'string' || !stored) return '';
  const parts = stored.split('.');
  if (parts.length !== 3 || !parts[0] || !parts[1] || !parts[2]) return '';
  try {
    const decipher = crypto.createDecipheriv(
      'aes-256-gcm',
      key,
      Buffer.from(parts[0], 'base64url'),
    );
    decipher.setAuthTag(Buffer.from(parts[1], 'base64url'));
    const plain = Buffer.concat([
      decipher.update(Buffer.from(parts[2], 'base64url')),
      decipher.final(),
    ]);
    return plain.toString('utf8');
  } catch (_) {
    return '';
  }
}

function jwtSecret() {
  return process.env.JWT_SECRET || 'your_secret_key';
}

function signOAuthState(userId) {
  return jwt.sign(
    { userId: String(userId), purpose: STATE_PURPOSE },
    jwtSecret(),
    { expiresIn: '10m' },
  );
}

function readOAuthState(state) {
  if (typeof state !== 'string' || !state.trim()) return null;
  try {
    const decoded = jwt.verify(state, jwtSecret());
    if (!decoded || decoded.purpose !== STATE_PURPOSE) return null;
    const userId = typeof decoded.userId === 'string' ? decoded.userId.trim() : '';
    return userId || null;
  } catch (_) {
    return null;
  }
}

function authorizationUrl(userId) {
  const params = new URLSearchParams({
    client_id: clientId(),
    redirect_uri: redirectUri(),
    response_type: 'code',
    scope: FREEBUSY_SCOPE,
    access_type: 'offline',
    prompt: 'consent',
    include_granted_scopes: 'false',
    state: signOAuthState(userId),
  });
  return `${AUTH_URL}?${params.toString()}`;
}

function scopeIsFreeBusyOnly(scope) {
  if (typeof scope !== 'string' || !scope.trim()) return true;
  const parts = scope.trim().split(/\s+/).filter(Boolean);
  if (!parts.includes(FREEBUSY_SCOPE)) return false;
  return parts.every((part) => ALLOWED_SCOPES.has(part));
}

async function postForm(url, fields) {
  const body = new URLSearchParams(fields);
  return axios.post(url, body.toString(), {
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    timeout: 15000,
    validateStatus: () => true,
  });
}

async function exchangeAuthorizationCode(code) {
  const response = await postForm(TOKEN_URL, {
    code,
    client_id: clientId(),
    client_secret: clientSecret(),
    redirect_uri: redirectUri(),
    grant_type: 'authorization_code',
  });
  return response;
}

async function refreshAccessToken(refreshToken) {
  const response = await postForm(TOKEN_URL, {
    refresh_token: refreshToken,
    client_id: clientId(),
    client_secret: clientSecret(),
    grant_type: 'refresh_token',
  });
  return response;
}

async function revokeRefreshToken(refreshToken) {
  if (!refreshToken) return;
  try {
    await postForm(REVOKE_URL, { token: refreshToken });
  } catch (_) {
    // Local disconnect still proceeds if Google cannot be reached.
  }
}

function busyBlocksFromCalendar(calendar) {
  if (!calendar || typeof calendar !== 'object') return { ok: false, blocks: [] };
  if (Array.isArray(calendar.errors) && calendar.errors.length) {
    return { ok: false, blocks: [] };
  }
  const busy = Array.isArray(calendar.busy) ? calendar.busy : [];
  const blocks = [];
  for (const row of busy) {
    if (!row || typeof row !== 'object') continue;
    const start = typeof row.start === 'string' ? row.start : '';
    const end = typeof row.end === 'string' ? row.end : '';
    if (!start || !end) continue;
    const startMs = Date.parse(start);
    const endMs = Date.parse(end);
    if (Number.isNaN(startMs) || Number.isNaN(endMs) || endMs <= startMs) continue;
    blocks.push({ start, end });
  }
  return { ok: true, blocks };
}

async function queryFreeBusy(accessToken, timeMin, timeMax) {
  const response = await axios.post(
    FREEBUSY_URL,
    {
      timeMin,
      timeMax,
      items: [{ id: 'primary' }],
    },
    {
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      timeout: 15000,
      validateStatus: () => true,
    },
  );
  return response;
}

async function loadStoredRefreshToken(userId) {
  const user = await User.findById(userId)
    .select('+googleCalendarRefreshTokenEncrypted')
    .lean();
  if (!user) return '';
  return decryptRefreshToken(user.googleCalendarRefreshTokenEncrypted);
}

async function saveRefreshToken(userId, refreshToken) {
  const encrypted = encryptRefreshToken(refreshToken);
  await User.updateOne(
    { _id: userId },
    {
      $set: {
        googleCalendarRefreshTokenEncrypted: encrypted,
        googleCalendarConnectedAt: new Date(),
      },
    },
  );
}

async function clearCalendarConnection(userId) {
  await User.updateOne(
    { _id: userId },
    {
      $unset: {
        googleCalendarRefreshTokenEncrypted: '',
        googleCalendarConnectedAt: '',
      },
    },
  );
}

async function calendarConnected(userId) {
  const user = await User.findById(userId)
    .select('+googleCalendarRefreshTokenEncrypted googleCalendarConnectedAt')
    .lean();
  if (!user) return false;
  const stored = user.googleCalendarRefreshTokenEncrypted;
  return typeof stored === 'string' && stored.length > 0;
}

function tokenInvalid(response) {
  if (!response) return true;
  if (response.status === 400 || response.status === 401) return true;
  const error = response.data && response.data.error;
  return error === 'invalid_grant' || error === 'invalid_token';
}

// Refresh, query primary free/busy, and return busy start/end only.
// A revoked or expired grant clears the stored token and reports disconnected.
async function freeBusyForUser(userId, timeMin, timeMax) {
  const refreshToken = await loadStoredRefreshToken(userId);
  if (!refreshToken) {
    if (await calendarConnected(userId)) await clearCalendarConnection(userId);
    return { connected: false, blocks: [] };
  }

  let tokenResponse;
  try {
    tokenResponse = await refreshAccessToken(refreshToken);
  } catch (_) {
    return { connected: false, blocks: [] };
  }
  if (tokenInvalid(tokenResponse) || tokenResponse.status !== 200) {
    if (tokenInvalid(tokenResponse)) await clearCalendarConnection(userId);
    return { connected: false, blocks: [] };
  }
  const accessToken = tokenResponse.data && tokenResponse.data.access_token;
  if (typeof accessToken !== 'string' || !accessToken) {
    await clearCalendarConnection(userId);
    return { connected: false, blocks: [] };
  }
  const nextRefresh = tokenResponse.data && tokenResponse.data.refresh_token;
  if (typeof nextRefresh === 'string' && nextRefresh.trim()) {
    await saveRefreshToken(userId, nextRefresh.trim());
  }

  let busyResponse;
  try {
    busyResponse = await queryFreeBusy(accessToken, timeMin, timeMax);
  } catch (_) {
    return { connected: false, blocks: [] };
  }
  if (busyResponse.status === 401 || busyResponse.status === 403) {
    await clearCalendarConnection(userId);
    return { connected: false, blocks: [] };
  }
  if (busyResponse.status !== 200 || !busyResponse.data) {
    return { connected: false, blocks: [] };
  }
  const calendars = busyResponse.data.calendars && typeof busyResponse.data.calendars === 'object'
    ? busyResponse.data.calendars
    : {};
  const parsed = busyBlocksFromCalendar(calendars.primary);
  if (!parsed.ok) {
    return { connected: false, blocks: [] };
  }
  return { connected: true, blocks: parsed.blocks };
}

module.exports = {
  FREEBUSY_SCOPE,
  AUTH_URL,
  TOKEN_URL,
  REVOKE_URL,
  FREEBUSY_URL,
  ENCRYPTION_MESSAGE,
  CONFIG_MESSAGE,
  clientId,
  clientSecret,
  redirectUri,
  oauthConfigured,
  encryptionConfigured,
  encryptRefreshToken,
  decryptRefreshToken,
  signOAuthState,
  readOAuthState,
  authorizationUrl,
  scopeIsFreeBusyOnly,
  exchangeAuthorizationCode,
  refreshAccessToken,
  revokeRefreshToken,
  busyBlocksFromCalendar,
  queryFreeBusy,
  loadStoredRefreshToken,
  saveRefreshToken,
  clearCalendarConnection,
  calendarConnected,
  freeBusyForUser,
};
