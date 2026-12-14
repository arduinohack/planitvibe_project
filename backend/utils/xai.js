const fs = require('fs');
const axios = require('axios');

const XAI_LOG_DIR = '/var/log/planitvibe/xai';

function xaiLogEnabled() {
  return String(process.env.XAI_LOG_ENABLED || '').trim().toLowerCase() === 'true';
}

function fileToken(value, fallback) {
  const text = String(value || '').trim().replace(/[^A-Za-z0-9._-]/g, '');
  return text || fallback;
}

function xaiLogId(userId, planId, fn) {
  return `${fileToken(userId, 'anon')}-${fileToken(planId, 'none')}-${Date.now()}-${fileToken(fn, 'UNKNOWN')}`;
}

async function ensureXaiLogDir() {
  if (!xaiLogEnabled()) return;
  try {
    await fs.promises.mkdir(XAI_LOG_DIR, { recursive: true });
  } catch (error) {
    console.error('xAI log directory failed:', error && error.message ? error.message : 'mkdir failed');
  }
}

async function writeXaiLog(id, kind, payload) {
  if (!xaiLogEnabled()) return;
  try {
    await fs.promises.mkdir(XAI_LOG_DIR, { recursive: true });
    const file = `${XAI_LOG_DIR}/${id}-${kind}.json`;
    await fs.promises.writeFile(file, JSON.stringify(payload));
  } catch (error) {
    console.error('xAI log write failed:', error && error.message ? error.message : 'write failed');
  }
}

// Posts one xAI request. Logging is optional and never blocks the call.
async function postXai({
  endpoint,
  body,
  headers,
  timeout,
  validateStatus,
  userId,
  planId,
  function: fn,
}) {
  const id = xaiLogId(userId, planId, fn);
  await writeXaiLog(id, 'request', {
    timestamp: new Date().toISOString(),
    userId: userId || null,
    planId: planId || null,
    function: fileToken(fn, 'UNKNOWN'),
    endpoint,
    model: body && body.model,
    body,
  });
  const started = Date.now();
  const config = { headers, timeout };
  if (typeof validateStatus === 'function') config.validateStatus = validateStatus;
  try {
    const response = await axios.post(endpoint, body, config);
    await writeXaiLog(id, 'response', {
      timestamp: new Date().toISOString(),
      durationMs: Date.now() - started,
      httpStatus: response && response.status,
      body: response && response.data,
    });
    return response;
  } catch (error) {
    const status = error && error.response ? error.response.status : null;
    await writeXaiLog(id, 'response', {
      timestamp: new Date().toISOString(),
      durationMs: Date.now() - started,
      httpStatus: status,
      error: error && error.message ? error.message : 'request failed',
      body: error && error.response ? error.response.data : null,
    });
    throw error;
  }
}

module.exports = {
  XAI_LOG_DIR,
  xaiLogEnabled,
  ensureXaiLogDir,
  postXai,
};
