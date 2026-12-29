const {
  readQuery,
  buildSummary,
  clipBlocks,
} = require('../utils/freeBusySummary');

describe('free/busy summary', () => {
  test('rejects a one-sided time window', () => {
    expect(readQuery({ startDate: '2026-08-01', endDate: '2026-08-02', windowStart: '09:00' }, 'UTC').error)
      .toBe('windowStart and windowEnd must both be set');
  });

  test('clips busy blocks to the requested window and keeps start/end only', () => {
    const clipped = clipBlocks(
      [{
        start: '2026-08-01T08:00:00.000Z',
        end: '2026-08-01T10:30:00.000Z',
        title: 'Secret',
      }],
      Date.parse('2026-08-01T09:00:00.000Z'),
      Date.parse('2026-08-01T17:00:00.000Z'),
    );
    expect(clipped).toEqual([{
      start: '2026-08-01T09:00:00.000Z',
      end: '2026-08-01T10:30:00.000Z',
    }]);
  });

  test('a connected member with no overlap is free', () => {
    const query = readQuery({ startDate: '2026-08-01', endDate: '2026-08-01' }, 'UTC');
    const summary = buildSummary(query, [{
      userId: 'ada',
      name: 'Ada Lovelace',
      connected: true,
      blocks: [],
    }]);
    expect(summary.days[0].free).toEqual([{ userId: 'ada', name: 'Ada Lovelace' }]);
    expect(summary.days[0].busy).toEqual([]);
  });
});
