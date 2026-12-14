const axios = require('axios');

const TIMEOUT_MS = 4000;
const MAX_BYTES = 1048576;
const MAX_TITLE = 300;

function emptyTitle() {
  return { title: '' };
}

function blockedHost(hostname) {
  const host = String(hostname || '').replace(/^\[|\]$/g, '').toLowerCase();
  if (!host) return true;
  if (host === 'localhost' || host.endsWith('.localhost') || host.endsWith('.local')) return true;
  if (host === '0.0.0.0' || host === '::1' || host === '::') return true;
  if (host === '169.254.169.254' || host === 'metadata.google.internal') return true;
  const v4 = host.match(/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/);
  if (!v4) return false;
  const parts = v4.slice(1).map((part) => Number(part));
  if (parts.some((part) => part > 255)) return true;
  const a = parts[0];
  const b = parts[1];
  if (a === 10 || a === 127 || a === 0) return true;
  if (a === 169 && b === 254) return true;
  if (a === 172 && b >= 16 && b <= 31) return true;
  if (a === 192 && b === 168) return true;
  if (a === 100 && b >= 64 && b <= 127) return true;
  return false;
}

function decodeEntities(value) {
  return String(value || '')
    .replace(/&#(\d+);/g, (_, digits) => {
      const code = Number(digits);
      if (!Number.isFinite(code) || code <= 0 || code > 0x10ffff) return '';
      return String.fromCodePoint(code);
    })
    .replace(/&#x([0-9a-f]+);/gi, (_, digits) => {
      const code = parseInt(digits, 16);
      if (!Number.isFinite(code) || code <= 0 || code > 0x10ffff) return '';
      return String.fromCodePoint(code);
    })
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'");
}

function clipTitle(value) {
  const text = decodeEntities(value).replace(/\s+/g, ' ').trim();
  if (text.length <= MAX_TITLE) return text;
  return text.slice(0, MAX_TITLE).trim();
}

function metaContent(tag) {
  const quoted = tag.match(/\bcontent\s*=\s*["']([^"']*)["']/i);
  if (quoted) return quoted[1];
  const bare = tag.match(/\bcontent\s*=\s*([^\s>]+)/i);
  return bare ? bare[1] : '';
}

function pageTitle(html) {
  const text = String(html || '').slice(0, MAX_BYTES);
  const tags = text.match(/<meta\b[^>]*>/gi) || [];
  for (const tag of tags) {
    const named = tag.match(/\b(?:property|name)\s*=\s*["']([^"']+)["']/i);
    if (!named || named[1].toLowerCase() !== 'og:title') continue;
    const title = clipTitle(metaContent(tag));
    if (title) return title;
  }
  const title = text.match(/<title\b[^>]*>([\s\S]*?)<\/title>/i);
  return title ? clipTitle(title[1]) : '';
}

function allowedPageUrl(rawUrl) {
  let parsed;
  try {
    parsed = new URL(String(rawUrl || '').trim());
  } catch (err) {
    return null;
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return null;
  if (parsed.username || parsed.password) return null;
  if (blockedHost(parsed.hostname)) return null;
  return parsed;
}

async function fetchLinkTitle(rawUrl) {
  const parsed = allowedPageUrl(rawUrl);
  if (!parsed) return emptyTitle();
  try {
    const response = await axios.get(parsed.toString(), {
      timeout: TIMEOUT_MS,
      maxRedirects: 2,
      maxContentLength: MAX_BYTES,
      maxBodyLength: MAX_BYTES,
      responseType: 'text',
      validateStatus: () => true,
      headers: {
        Accept: 'text/html,application/xhtml+xml',
        'User-Agent': 'PlanItVibe',
      },
      beforeRedirect: (options) => {
        const host = options.hostname || options.host;
        if (blockedHost(host) || (options.protocol !== 'http:' && options.protocol !== 'https:')) {
          const blocked = new Error('Blocked redirect');
          blocked.code = 'ERR_BLOCKED_REDIRECT';
          throw blocked;
        }
      },
    });
    if (!response || response.status < 200 || response.status >= 300) return emptyTitle();
    return { title: pageTitle(response.data) };
  } catch (err) {
    return emptyTitle();
  }
}

module.exports = {
  fetchLinkTitle,
  pageTitle,
  blockedHost,
};
