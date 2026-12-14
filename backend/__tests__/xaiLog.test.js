jest.mock('axios', () => ({
  post: jest.fn(),
}));

jest.mock('fs', () => ({
  promises: {
    mkdir: jest.fn(),
    writeFile: jest.fn(),
  },
}));

const fs = require('fs');
const axios = require('axios');
const { XAI_LOG_DIR, ensureXaiLogDir, postXai } = require('../utils/xai');

const ENDPOINT = 'https://api.x.ai/v1/responses';
const previousFlag = process.env.XAI_LOG_ENABLED;

function requestCall() {
  return {
    endpoint: ENDPOINT,
    body: { model: 'grok-4.7', input: 'Trip Confirmation #HBBMCN' },
    headers: {
      Authorization: 'Bearer secret-key',
      'Content-Type': 'application/json',
    },
    timeout: 30000,
    validateStatus: () => true,
    userId: 'user-1',
    planId: 'plan-9',
    function: 'AIRLINE_NOTICE',
  };
}

beforeEach(() => {
  delete process.env.XAI_LOG_ENABLED;
  axios.post.mockReset();
  fs.promises.mkdir.mockReset();
  fs.promises.writeFile.mockReset();
  fs.promises.mkdir.mockResolvedValue(undefined);
  fs.promises.writeFile.mockResolvedValue(undefined);
});

afterEach(() => {
  if (previousFlag == null) delete process.env.XAI_LOG_ENABLED;
  else process.env.XAI_LOG_ENABLED = previousFlag;
});

describe('xAI disk log', () => {
  test('logging stays off unless XAI_LOG_ENABLED is true', async () => {
    axios.post.mockResolvedValue({ status: 200, data: { output_text: 'ok' } });
    const response = await postXai(requestCall());
    expect(response.data).toEqual({ output_text: 'ok' });
    expect(fs.promises.writeFile).not.toHaveBeenCalled();
    expect(fs.promises.mkdir).not.toHaveBeenCalled();
    expect(axios.post).toHaveBeenCalledWith(
      ENDPOINT,
      requestCall().body,
      expect.objectContaining({ timeout: 30000 }),
    );

    process.env.XAI_LOG_ENABLED = 'false';
    await postXai(requestCall());
    expect(fs.promises.writeFile).not.toHaveBeenCalled();
    await ensureXaiLogDir();
    expect(fs.promises.mkdir).not.toHaveBeenCalled();
  });

  test('an enabled call writes a matching request and response pair', async () => {
    process.env.XAI_LOG_ENABLED = 'true';
    axios.post.mockImplementation(() => {
      expect(fs.promises.writeFile).toHaveBeenCalledTimes(1);
      return Promise.resolve({ status: 200, data: { output_text: 'legs' } });
    });

    const response = await postXai(requestCall());
    expect(response.status).toBe(200);
    expect(fs.promises.mkdir).toHaveBeenCalledWith(XAI_LOG_DIR, { recursive: true });
    expect(fs.promises.writeFile).toHaveBeenCalledTimes(2);

    const requestPath = fs.promises.writeFile.mock.calls[0][0];
    const responsePath = fs.promises.writeFile.mock.calls[1][0];
    expect(requestPath).toMatch(
      /^\/var\/log\/planitvibe\/xai\/user-1-plan-9-\d{13}-AIRLINE_NOTICE-request\.json$/,
    );
    expect(responsePath).toBe(requestPath.replace('-request.json', '-response.json'));

    const requestLog = JSON.parse(fs.promises.writeFile.mock.calls[0][1]);
    expect(requestLog.userId).toBe('user-1');
    expect(requestLog.planId).toBe('plan-9');
    expect(requestLog.function).toBe('AIRLINE_NOTICE');
    expect(requestLog.endpoint).toBe(ENDPOINT);
    expect(requestLog.model).toBe('grok-4.7');
    expect(requestLog.body.input).toBe('Trip Confirmation #HBBMCN');
    expect(requestLog.timestamp).toEqual(expect.any(String));
    expect(fs.promises.writeFile.mock.calls[0][1]).not.toContain('secret-key');

    const responseLog = JSON.parse(fs.promises.writeFile.mock.calls[1][1]);
    expect(responseLog.httpStatus).toBe(200);
    expect(responseLog.durationMs).toEqual(expect.any(Number));
    expect(responseLog.body).toEqual({ output_text: 'legs' });
    expect(responseLog.timestamp).toEqual(expect.any(String));
  });

  test('a missing user and plan use anon and none', async () => {
    process.env.XAI_LOG_ENABLED = 'true';
    axios.post.mockResolvedValue({ status: 200, data: {} });
    await postXai({
      endpoint: ENDPOINT,
      body: { model: 'grok-4.7', input: 'hi' },
      timeout: 1000,
    });
    const requestPath = fs.promises.writeFile.mock.calls[0][0];
    expect(requestPath).toMatch(
      /^\/var\/log\/planitvibe\/xai\/anon-none-\d{13}-UNKNOWN-request\.json$/,
    );
  });

  test('an xAI error is logged and still thrown', async () => {
    process.env.XAI_LOG_ENABLED = 'true';
    const failure = new Error('timeout of 30000ms exceeded');
    failure.code = 'ECONNABORTED';
    axios.post.mockRejectedValue(failure);

    await expect(postXai(requestCall())).rejects.toThrow('timeout of 30000ms exceeded');
    const responseLog = JSON.parse(fs.promises.writeFile.mock.calls[1][1]);
    expect(responseLog.httpStatus).toBeNull();
    expect(responseLog.error).toBe('timeout of 30000ms exceeded');
    expect(responseLog.durationMs).toEqual(expect.any(Number));
  });

  test('a logging failure does not stop the xAI call', async () => {
    process.env.XAI_LOG_ENABLED = 'true';
    fs.promises.writeFile.mockRejectedValue(new Error('disk full'));
    axios.post.mockResolvedValue({ status: 200, data: { output_text: 'ok' } });
    const spy = jest.spyOn(console, 'error').mockImplementation(() => {});

    const response = await postXai(requestCall());
    expect(response.data).toEqual({ output_text: 'ok' });
    expect(spy).toHaveBeenCalledWith('xAI log write failed:', 'disk full');
    spy.mockRestore();
  });

  test('startup creates the log directory only when logging is enabled', async () => {
    await ensureXaiLogDir();
    expect(fs.promises.mkdir).not.toHaveBeenCalled();
    process.env.XAI_LOG_ENABLED = 'true';
    await ensureXaiLogDir();
    expect(fs.promises.mkdir).toHaveBeenCalledWith(XAI_LOG_DIR, { recursive: true });
  });
});
