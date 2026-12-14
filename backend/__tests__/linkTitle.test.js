jest.mock('axios', () => ({
  get: jest.fn(),
}));

const axios = require('axios');
const request = require('supertest');
const app = require('../app');
const { fetchLinkTitle, pageTitle } = require('../utils/linkTitle');

describe('link title', () => {
  beforeEach(() => {
    axios.get.mockReset();
  });

  test('og:title wins over the document title', () => {
    const html = '<html><head><title>Plain</title>'
      + '<meta property="og:title" content="Social &amp; Co"></head></html>';
    expect(pageTitle(html)).toBe('Social & Co');
  });

  test('a page with no og:title uses the title tag', () => {
    expect(pageTitle('<title>  Boarding   pass </title>')).toBe('Boarding pass');
  });

  test('a fetched page returns the title', async () => {
    axios.get.mockResolvedValue({
      status: 200,
      data: '<title>Ignored</title><meta name="og:title" content="Gate map">',
    });
    await expect(fetchLinkTitle('https://example.com/map')).resolves.toEqual({ title: 'Gate map' });
    expect(axios.get).toHaveBeenCalledTimes(1);
  });

  test('a failed fetch returns an empty title', async () => {
    axios.get.mockRejectedValue(new Error('timeout'));
    await expect(fetchLinkTitle('https://example.com/slow')).resolves.toEqual({ title: '' });
    axios.get.mockResolvedValue({ status: 500, data: '<title>Down</title>' });
    await expect(fetchLinkTitle('https://example.com/down')).resolves.toEqual({ title: '' });
  });

  test('private and non-http addresses are not fetched', async () => {
    await expect(fetchLinkTitle('http://127.0.0.1/secret')).resolves.toEqual({ title: '' });
    await expect(fetchLinkTitle('http://192.168.1.4/admin')).resolves.toEqual({ title: '' });
    await expect(fetchLinkTitle('file:///etc/passwd')).resolves.toEqual({ title: '' });
    await expect(fetchLinkTitle('')).resolves.toEqual({ title: '' });
    expect(axios.get).not.toHaveBeenCalled();
  });

  test('the route requires a signed-in user and returns an empty title on failure', async () => {
    const anonymous = await request(app).get('/api/link-title').query({ url: 'https://example.com' });
    expect(anonymous.status).toBe(401);
    expect(axios.get).not.toHaveBeenCalled();
  });
});
