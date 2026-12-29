const express = require('express');
const authMiddleware = require('./middleware/auth');
const { ipLimiter, authenticatedLimiter } = require('./middleware/rateLimit');
const requireAdmin = require('./middleware/requireAdmin');
const morgan = require('morgan');
const cors = require('cors');

const app = express();

// One proxy hop (Nginx). req.ip is then the client address.
app.set('trust proxy', 1);

// These origins stay allowed in every environment.
// Development (and an unset NODE_ENV) also allows http://localhost and
// http://127.0.0.1 on any port. Requests with no Origin stay allowed. Never emit *.
const adminOrigins = new Set([
  'http://localhost:5500',
  'http://127.0.0.1:5500',
  'http://localhost:8080',
  'http://192.168.1.140:8081',
  'http://192.168.1.140:5501',
  'https://planitvibe.com',
  'https://www.planitvibe.com',
  'https://admin.planitvibe.com',
  'https://impexp.planitvibe.com',
]);

const devLocalOrigin = /^http:\/\/(?:localhost|127\.0\.0\.1):\d+$/;

function developmentCors() {
  const env = process.env.NODE_ENV;
  if (env == null) return true;
  const value = String(env).trim();
  return value === '' || value === 'development';
}

function allowsBrowserOrigin(origin) {
  if (!origin) return true;
  if (adminOrigins.has(origin)) return true;
  return developmentCors() && devLocalOrigin.test(origin);
}

app.use(cors({
  origin(origin, callback) {
    if (!allowsBrowserOrigin(origin)) {
      callback(null, false);
      return;
    }
    callback(null, origin || true);
  },
  methods: ['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
  allowedHeaders: ['Authorization', 'Content-Type'],
  exposedHeaders: ['Content-Disposition'],
  optionsSuccessStatus: 204,
}));
// Before auth. Signed-in calls carry Authorization and use the per-user window.
app.use(ipLimiter);
// Stripe signs the raw body. This route stays before express.json().
app.use(
  '/api/stripe/webhook',
  express.raw({ type: 'application/json' }),
  require('./routes/stripe'),
);
app.use(express.json());  // Parses JSON bodies from requests (e.g., { name: 'Paris Trip' })
app.use(morgan('dev'));  // Logs requests to console
app.use('/api', require('./middleware/requestLog'));

// Mount auth routes (e.g., POST /api/auth/login)
app.use('/api/auth', require('./routes/auth'));

// Google OAuth redirect. No login token. State binds the grant to the user.
const { callbackRouter, userRouter: googleCalendarUserRouter } = require('./routes/googleCalendar');
app.use('/api/google-calendar', callbackRouter);

// Per-user settings, including the header stencil. Any logged-in user, only their own record.
// The older users router stays unmounted; its delete handler is not this API.
const { settingsRouter } = require('./routes/users');
app.use('/api/users', authMiddleware, authenticatedLimiter, settingsRouter, googleCalendarUserRouter);

// Mount plans routes WITH authMiddleware (protects all /api/plans/*)
const plansRouter = require('./routes/plans');
const { planInviteRouter, invitesRouter } = require('./routes/invites');
const { activityAttachmentRouter, attachmentRouter, planAttachmentRouter } = require('./routes/attachments');
app.use('/api/plans', authMiddleware, authenticatedLimiter, plansRouter, planAttachmentRouter, planInviteRouter, require('./routes/planFreeBusy'));
app.use('/api/templates', authMiddleware, authenticatedLimiter, require('./routes/templates'));
const { publicRouter, ownerRouter } = require('./routes/publishedTemplates');
app.use('/api/public/templates', publicRouter);
// Logged-out GET / and GET /:id are the public gallery. A signed-in GET /
// falls through to the owner list. Feedback stays on the owner router.
app.use('/api/published-templates', publicRouter);
app.use('/api/published-templates', authMiddleware, authenticatedLimiter, ownerRouter);

// Activity API. The handlers live at /api/activities. /api/events is not mounted.
const eventRoutes = require('./routes/events');
app.use('/api/activities', eventRoutes);
app.use('/api/activities', activityAttachmentRouter);
app.use('/api/attachments', attachmentRouter);

// Place search. Auth is on the route. Owner or Collaborator only.
app.use('/api/places', require('./routes/places'));

// Page title for an activity link. Any signed-in user. Failure is an empty title.
app.use('/api/link-title', authMiddleware, authenticatedLimiter, require('./routes/linkTitle'));

// Airport codes. Auth is on the route. The client caches the full list.
app.use('/api/airports', require('./routes/airports'));

// Airline codes. Auth is on the route. The client caches the full list.
app.use('/api/airlines', require('./routes/airlines'));

// Mount invites routes WITH authMiddleware (protects all /api/invites/*)
app.use('/api/invites', authMiddleware, authenticatedLimiter, invitesRouter);

app.use('/api/admin', authMiddleware, authenticatedLimiter, requireAdmin, require('./routes/admin'));

// Temp test routes for auth (remove after Phase 2 testing)
app.get('/api/test-auth', authMiddleware, authenticatedLimiter, (req, res) => {
  res.json({ msg: 'Auth works!', userId: req.user.userId });
});

app.get('/api/protected', authMiddleware, authenticatedLimiter, (req, res) => {
  res.json({ msg: 'You\'re in!', userId: req.user.userId });
});

// Basic root route (health check)
app.get('/', (req, res) => {
  res.send('PlanItVibe Backend is running!');
});

module.exports = app;
module.exports.allowsBrowserOrigin = allowsBrowserOrigin;
