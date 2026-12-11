const { rateLimit, MemoryStore, ipKeyGenerator } = require('express-rate-limit');
const { RedisStore } = require('rate-limit-redis');

const TOO_MANY_REQUESTS = { error: 'Too many requests. Please try again later.' };

// The rest of the suite shares a few addresses. Those files leave this unset.
// The API rate-limit tests set it so these windows apply.
function limitsOffForSuite() {
  return process.env.JEST_WORKER_ID != null && process.env.API_RATE_LIMIT !== '1';
}

function pathWithoutQuery(url) {
  const value = String(url || '');
  const query = value.indexOf('?');
  return query === -1 ? value : value.slice(0, query);
}

function skipCommon(req) {
  if (limitsOffForSuite()) return true;
  const method = String(req.method || '').toUpperCase();
  if (method === 'OPTIONS') return true;
  const path = pathWithoutQuery(req.originalUrl || req.url);
  if (method === 'GET' && path.startsWith('/api/admin/logs')) return true;
  return false;
}

// global.redisClient is set in server.js after this module loads, and it is
// null when Redis is down. Memory covers that gap. Once the client exists,
// hits move to Redis so every process shares one window.
function createStore(prefix) {
  const memory = new MemoryStore();
  let redis = null;
  let boundClient = null;
  let opening = null;

  const store = {
    localKeys: true,
    prefix,
    windowMs: 60 * 1000,
    init(options) {
      store.windowMs = options.windowMs;
      memory.init(options);
    },
    async redisStore() {
      const client = global.redisClient;
      if (!client || typeof client.sendCommand !== 'function') return null;
      if (redis && boundClient === client) return redis;
      if (opening && boundClient === client) return opening;

      boundClient = client;
      redis = null;
      opening = (async () => {
        const next = new RedisStore({
          prefix,
          sendCommand: (...args) => {
            const current = global.redisClient;
            if (!current || typeof current.sendCommand !== 'function') {
              throw new Error('Redis client is not connected');
            }
            return current.sendCommand(args);
          },
        });
        await next.init({ windowMs: store.windowMs });
        redis = next;
        return next;
      })();

      try {
        return await opening;
      } finally {
        opening = null;
      }
    },
    async increment(key) {
      const shared = await store.redisStore();
      if (shared) return shared.increment(key);
      return memory.increment(key);
    },
    async decrement(key) {
      const shared = await store.redisStore();
      if (shared) return shared.decrement(key);
      return memory.decrement(key);
    },
    async resetKey(key) {
      const shared = await store.redisStore();
      if (shared) await shared.resetKey(key);
      await memory.resetKey(key);
    },
    async resetAll() {
      await memory.resetAll();
    },
    shutdown() {
      memory.shutdown();
    },
  };

  return store;
}

const userStore = createStore('rl:user:');
const ipStore = createStore('rl:ip:');

function userKey(req) {
  // Set before the hit is stored so a second auth pass on the same request
  // does not count again. Plans and several other routers authenticate twice.
  req._userRateCounted = true;
  const user = req.user || {};
  return String(user.userId || user.id);
}

function skipUser(req) {
  if (req._userRateCounted) return true;
  if (skipCommon(req)) return true;
  const user = req.user;
  if (!user) return true;
  const userId = user.userId || user.id;
  return userId == null || userId === '';
}

// ipKeyGenerator keeps the IPv6 check in express-rate-limit from rejecting this.
function ipKey(req) {
  return ipKeyGenerator(req.ip);
}

function skipIp(req) {
  if (skipCommon(req)) return true;
  // The user window is 120 and the IP window is 30. Counting a signed-in
  // call against both would stop that user at 30. The Authorization header
  // is the only signal available here, because this limiter runs before auth.
  // A bad token then gets 401 and spends neither budget.
  const header = req.headers && req.headers.authorization;
  if (typeof header === 'string' && header.trim()) return true;
  const user = req.user;
  if (user && (user.userId || user.id)) return true;
  return false;
}

const limiterOptions = {
  windowMs: 60 * 1000,
  standardHeaders: true,
  legacyHeaders: false,
  message: TOO_MANY_REQUESTS,
  statusCode: 429,
};

const authenticatedLimiter = rateLimit({
  ...limiterOptions,
  max: 120,
  keyGenerator: userKey,
  skip: skipUser,
  store: userStore,
});

const ipLimiter = rateLimit({
  ...limiterOptions,
  max: 30,
  keyGenerator: ipKey,
  skip: skipIp,
  store: ipStore,
});

async function resetApiRateLimits() {
  await Promise.all([
    userStore.resetAll(),
    ipStore.resetAll(),
  ]);
}

function shutdownApiRateLimits() {
  userStore.shutdown();
  ipStore.shutdown();
}

module.exports = {
  authenticatedLimiter,
  ipLimiter,
  resetApiRateLimits,
  shutdownApiRateLimits,
  TOO_MANY_REQUESTS,
};
