const DEFAULT_WEB_BASE = 'https://planitvibe.com';

function webBaseUrl() {
  const configured = typeof process.env.WEB_BASE_URL === 'string'
    ? process.env.WEB_BASE_URL.trim()
    : '';
  const base = (configured || DEFAULT_WEB_BASE).replace(/\/+$/, '');
  if (!/^https?:\/\//i.test(base)) return DEFAULT_WEB_BASE;
  return base;
}

module.exports = {
  DEFAULT_WEB_BASE,
  webBaseUrl,
};
