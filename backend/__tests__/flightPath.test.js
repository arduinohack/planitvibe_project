jest.mock('../utils/logger', () => ({
  info: jest.fn(),
  error: jest.fn(),
  warn: jest.fn(),
  debug: jest.fn(),
}));

const logger = require('../utils/logger');
const {
  orderedFlightStops,
  stopsFromQuery,
  fetchFlightPathPng,
  clearFlightPathCache,
} = require('../utils/flightPath');
const { STATIC_URL, GEOCODE_URL } = require('../utils/placeMap');

const PNG = Buffer.from([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
]);

function geocode(lat, lng, types) {
  return {
    status: 200,
    contentType: 'application/json',
    body: Buffer.from(JSON.stringify({
      status: 'OK',
      results: [{
        types: types || ['airport'],
        geometry: { location: { lat, lng } },
      }],
    })),
  };
}

function pngResponse() {
  return {
    status: 200,
    contentType: 'image/png',
    body: PNG,
  };
}

describe('ordered flight stops', () => {
  test('one leg is origin then destination', () => {
    const stops = orderedFlightStops({
      type: 'flight',
      legs: [{ originCode: 'atl', destinationCode: ' den ' }],
    });
    expect(stops.map((stop) => stop.key)).toEqual(['ATL', 'DEN']);
  });

  test('a connection keeps the shared airport once', () => {
    const stops = orderedFlightStops({
      legs: [
        { originCode: 'ATL', destinationCode: 'DEN' },
        { originCode: 'DEN', destinationCode: 'SEA' },
      ],
    });
    expect(stops.map((stop) => stop.key)).toEqual(['ATL', 'DEN', 'SEA']);
  });

  test('an open jaw keeps the new origin', () => {
    const stops = orderedFlightStops({
      legs: [
        { originCode: 'ATL', destinationCode: 'DEN' },
        { originCode: 'LAX', destinationCode: 'SEA' },
      ],
    });
    expect(stops.map((stop) => stop.key)).toEqual(['ATL', 'DEN', 'LAX', 'SEA']);
  });

  test('a round trip keeps the return on the path', () => {
    const stops = orderedFlightStops({
      legs: [
        { originCode: 'ATL', destinationCode: 'DEN' },
        { originCode: 'DEN', destinationCode: 'ATL' },
      ],
    });
    expect(stops.map((stop) => stop.key)).toEqual(['ATL', 'DEN', 'ATL']);
  });

  test('without legs, the activity origin and destination are one leg', () => {
    const stops = orderedFlightStops({
      originCode: 'ATL',
      destination: 'Seattle',
    });
    expect(stops.map((stop) => stop.key)).toEqual(['ATL', 'seattle']);
    expect(stops[1].kind).toBe('name');
  });

  test('query stops skip a repeated airport and accept a place id', () => {
    const stops = stopsFromQuery(['ATL', 'ATL', 'place:ChIJabc']);
    expect(stops.map((stop) => stop.key)).toEqual(['ATL', 'place:ChIJabc']);
    expect(stops[1].kind).toBe('place');
  });
});

describe('fetchFlightPathPng', () => {
  const previousKey = process.env.GOOGLE_MAPS_API_KEY;

  beforeEach(() => {
    clearFlightPathCache();
    logger.info.mockClear();
  });

  afterEach(() => {
    clearFlightPathCache();
    if (previousKey == null) delete process.env.GOOGLE_MAPS_API_KEY;
    else process.env.GOOGLE_MAPS_API_KEY = previousKey;
  });

  test('no API key is 503', async () => {
    delete process.env.GOOGLE_MAPS_API_KEY;
    const stops = orderedFlightStops({
      legs: [{ originCode: 'ATL', destinationCode: 'DEN' }],
    });
    const result = await fetchFlightPathPng(stops, { get: jest.fn() });
    expect(result).toEqual({ status: 503, msg: 'Google Maps is not configured' });
  });

  test('fewer than two stops is 400', async () => {
    process.env.GOOGLE_MAPS_API_KEY = 'test-key';
    const result = await fetchFlightPathPng(
      orderedFlightStops({ legs: [{ originCode: 'ATL' }] }),
      { get: jest.fn() },
    );
    expect(result).toEqual({ status: 400, msg: 'Need at least two airports' });
  });

  test('one leg requests two markers and a geodesic path, then uses the cache', async () => {
    process.env.GOOGLE_MAPS_API_KEY = 'secret-map-key';
    const get = jest.fn()
      .mockResolvedValueOnce(geocode(33.6407, -84.4277))
      .mockResolvedValueOnce(geocode(39.8561, -104.6737))
      .mockResolvedValueOnce(pngResponse());
    const stops = orderedFlightStops({
      legs: [{ originCode: 'ATL', destinationCode: 'DEN' }],
    });

    const result = await fetchFlightPathPng(stops, { get });
    expect(result.status).toBe(200);
    expect(result.png).toEqual(PNG);
    expect(get).toHaveBeenCalledTimes(3);

    const mapUrl = get.mock.calls[2][0];
    expect(mapUrl.startsWith(`${STATIC_URL}?`)).toBe(true);
    const params = new URL(mapUrl).searchParams;
    expect(params.getAll('markers')).toEqual([
      'color:0x0D7377|33.64070,-84.42770',
      'color:0x0D7377|39.85610,-104.67370',
    ]);
    expect(params.get('path')).toBe(
      'geodesic:true|color:0x0D7377ff|weight:4|33.64070,-84.42770|39.85610,-104.67370',
    );
    expect(params.get('center')).toBeNull();
    expect(params.get('zoom')).toBeNull();
    expect(params.get('key')).toBe('secret-map-key');
    expect(get.mock.calls[0][0].startsWith(`${GEOCODE_URL}?`)).toBe(true);
    expect(new URL(get.mock.calls[0][0]).searchParams.get('address')).toBe('ATL airport');

    get.mockClear();
    const again = await fetchFlightPathPng(stops, { get });
    expect(again.png).toEqual(PNG);
    expect(get).not.toHaveBeenCalled();
    expect(JSON.stringify(logger.info.mock.calls)).not.toContain('secret-map-key');
  });

  test('a multi-leg path marks each airport once and still draws every segment', async () => {
    process.env.GOOGLE_MAPS_API_KEY = 'test-key';
    const get = jest.fn()
      .mockResolvedValueOnce(geocode(33.6, -84.4))
      .mockResolvedValueOnce(geocode(39.8, -104.6))
      .mockResolvedValueOnce(pngResponse());
    const stops = orderedFlightStops({
      legs: [
        { originCode: 'ATL', destinationCode: 'DEN' },
        { originCode: 'DEN', destinationCode: 'ATL' },
      ],
    });

    const result = await fetchFlightPathPng(stops, { get });
    expect(result.status).toBe(200);
    const params = new URL(get.mock.calls[2][0]).searchParams;
    expect(params.getAll('markers')).toHaveLength(2);
    expect(params.get('path').split('|').slice(3)).toEqual([
      '33.60000,-84.40000',
      '39.80000,-104.60000',
      '33.60000,-84.40000',
    ]);
  });

  test('fewer than two resolved airports omits the static map', async () => {
    process.env.GOOGLE_MAPS_API_KEY = 'test-key';
    const get = jest.fn()
      .mockResolvedValueOnce(geocode(33.6, -84.4))
      .mockResolvedValueOnce({
        status: 200,
        contentType: 'application/json',
        body: Buffer.from(JSON.stringify({ status: 'ZERO_RESULTS', results: [] })),
      });
    const stops = orderedFlightStops({
      legs: [{ originCode: 'ATL', destinationCode: 'DEN' }],
    });
    const result = await fetchFlightPathPng(stops, { get });
    expect(result).toEqual({ status: 404, msg: 'Could not resolve the flight path' });
    expect(get).toHaveBeenCalledTimes(2);
  });

  test('a static map error is 502', async () => {
    process.env.GOOGLE_MAPS_API_KEY = 'test-key';
    const get = jest.fn()
      .mockResolvedValueOnce(geocode(33.6, -84.4))
      .mockResolvedValueOnce(geocode(39.8, -104.6))
      .mockResolvedValueOnce({
        status: 403,
        contentType: 'application/json',
        body: Buffer.from(JSON.stringify({ error_message: 'Static maps is not enabled.' })),
      });
    const stops = orderedFlightStops({
      legs: [{ originCode: 'ATL', destinationCode: 'DEN' }],
    });
    const result = await fetchFlightPathPng(stops, { get });
    expect(result).toEqual({ status: 502, msg: 'Static maps is not enabled.' });
  });
});
