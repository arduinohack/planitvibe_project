const express = require('express');
const User = require('../models/User');
const {
  CONFIG_MESSAGE,
  ENCRYPTION_MESSAGE,
  oauthConfigured,
  encryptionConfigured,
  authorizationUrl,
  readOAuthState,
  exchangeAuthorizationCode,
  scopeIsFreeBusyOnly,
  saveRefreshToken,
  loadStoredRefreshToken,
  revokeRefreshToken,
  clearCalendarConnection,
  calendarConnected,
} = require('../utils/googleCalendar');

const callbackRouter = express.Router();
const userRouter = express.Router();

function callerId(req) {
  const id = req.user && (req.user.userId || req.user.id);
  return typeof id === 'string' ? id : '';
}

function htmlPage(title, body) {
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${title}</title>
</head>
<body>
  <h1>${title}</h1>
  <p>${body}</p>
  <p>We only see busy times, not what you are doing.</p>
  <p>You can disconnect at any time.</p>
  <p>Only organizers of plans you belong to can request free/busy.</p>
</body>
</html>`;
}

function sendHtml(res, status, title, body) {
  res.status(status).type('html').send(htmlPage(title, body));
}

// GET /api/users/me/google-calendar
userRouter.get('/me/google-calendar', async (req, res) => {
  try {
    const userId = callerId(req);
    if (!userId) return res.status(401).json({ message: 'No token, authorization denied' });
    const user = await User.findById(userId).select('_id').lean();
    if (!user) return res.status(404).json({ message: 'User not found' });
    const connected = await calendarConnected(userId);
    return res.json({ connected });
  } catch (err) {
    console.error('Google Calendar status failed');
    return res.status(500).json({ message: 'Server error' });
  }
});

// POST /api/users/me/google-calendar/connect
// Returns the Google OAuth URL. Scope is calendar free/busy only.
userRouter.post('/me/google-calendar/connect', async (req, res) => {
  try {
    const userId = callerId(req);
    if (!userId) return res.status(401).json({ message: 'No token, authorization denied' });
    const user = await User.findById(userId).select('_id').lean();
    if (!user) return res.status(404).json({ message: 'User not found' });
    if (!oauthConfigured()) {
      return res.status(503).json({ message: CONFIG_MESSAGE });
    }
    if (!encryptionConfigured()) {
      return res.status(503).json({ message: ENCRYPTION_MESSAGE });
    }
    return res.json({ url: authorizationUrl(userId) });
  } catch (err) {
    console.error('Google Calendar connect failed');
    return res.status(500).json({ message: 'Server error' });
  }
});

// DELETE /api/users/me/google-calendar
userRouter.delete('/me/google-calendar', async (req, res) => {
  try {
    const userId = callerId(req);
    if (!userId) return res.status(401).json({ message: 'No token, authorization denied' });
    const user = await User.findById(userId).select('_id').lean();
    if (!user) return res.status(404).json({ message: 'User not found' });
    const refreshToken = await loadStoredRefreshToken(userId);
    if (refreshToken) await revokeRefreshToken(refreshToken);
    await clearCalendarConnection(userId);
    return res.json({ connected: false });
  } catch (err) {
    console.error('Google Calendar disconnect failed');
    return res.status(500).json({ message: 'Server error' });
  }
});

// GET /api/google-calendar/callback
// Google redirects here. No login token. State binds the grant to the user.
callbackRouter.get('/callback', async (req, res) => {
  try {
    const error = typeof req.query.error === 'string' ? req.query.error : '';
    if (error) {
      return sendHtml(
        res,
        400,
        'Google Calendar was not connected',
        'The Google Calendar connection was cancelled or denied.',
      );
    }
    const code = typeof req.query.code === 'string' ? req.query.code.trim() : '';
    const state = typeof req.query.state === 'string' ? req.query.state.trim() : '';
    const userId = readOAuthState(state);
    if (!code || !userId) {
      return sendHtml(
        res,
        400,
        'Google Calendar was not connected',
        'The Google Calendar connection request was invalid or expired.',
      );
    }
    if (!oauthConfigured() || !encryptionConfigured()) {
      return sendHtml(
        res,
        503,
        'Google Calendar was not connected',
        'Google Calendar is not configured on this server.',
      );
    }
    const user = await User.findById(userId).select('_id').lean();
    if (!user) {
      return sendHtml(
        res,
        400,
        'Google Calendar was not connected',
        'The Google Calendar connection request was invalid or expired.',
      );
    }

    const tokenResponse = await exchangeAuthorizationCode(code);
    if (!tokenResponse || tokenResponse.status !== 200 || !tokenResponse.data) {
      return sendHtml(
        res,
        400,
        'Google Calendar was not connected',
        'Google did not complete the calendar connection.',
      );
    }
    if (!scopeIsFreeBusyOnly(tokenResponse.data.scope)) {
      return sendHtml(
        res,
        400,
        'Google Calendar was not connected',
        'The granted permission was not free/busy only.',
      );
    }
    const refreshToken = typeof tokenResponse.data.refresh_token === 'string'
      ? tokenResponse.data.refresh_token.trim()
      : '';
    if (!refreshToken) {
      return sendHtml(
        res,
        400,
        'Google Calendar was not connected',
        'Google did not return a refresh token. Try connecting again.',
      );
    }
    await saveRefreshToken(userId, refreshToken);
    return sendHtml(
      res,
      200,
      'Google Calendar connected',
      'You can close this window and return to PlanItVibe.',
    );
  } catch (err) {
    console.error('Google Calendar callback failed');
    return sendHtml(
      res,
      500,
      'Google Calendar was not connected',
      'The Google Calendar connection could not be saved.',
    );
  }
});

module.exports = {
  callbackRouter,
  userRouter,
};
