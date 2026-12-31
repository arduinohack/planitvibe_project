const {
  clearPlaceMatch,
  hoursNoteForVisit,
  hoursForPlace,
  mapsDurationMinutes,
  sharpTransitDifference,
  transitNote,
  transitEnds,
  enrichPlanDayActivities,
  SEARCH_URL,
  ROUTES_URL,
} = require('../utils/planDayEnrich');

describe('plan day hours and transit notes', () => {
  const weekdayHours = {
    periods: [
      {
        open: { day: 3, hour: 10, minute: 0 },
        close: { day: 3, hour: 17, minute: 0 },
      },
    ],
  };

  test('a visit before opening is marked Opens at', () => {
    expect(hoursNoteForVisit(
      weekdayHours,
      '2026-10-28T08:00:00.000Z',
      '2026-10-28T09:30:00.000Z',
      'UTC',
    )).toBe('Opens at 10:00');
  });

  test('a visit after closing is marked Closed at this time', () => {
    expect(hoursNoteForVisit(
      weekdayHours,
      '2026-10-28T18:00:00.000Z',
      '2026-10-28T19:00:00.000Z',
      'UTC',
    )).toBe('Closed at this time');
  });

  test('a visit inside opening hours has no hours note', () => {
    expect(hoursNoteForVisit(
      weekdayHours,
      '2026-10-28T11:00:00.000Z',
      '2026-10-28T12:30:00.000Z',
      'UTC',
    )).toBe('');
  });

  test('a closed weekday is marked Closed at this time', () => {
    expect(hoursNoteForVisit(
      weekdayHours,
      '2026-10-29T11:00:00.000Z',
      '2026-10-29T12:30:00.000Z',
      'UTC',
    )).toBe('Closed at this time');
  });

  test('a later visit uses regular hours instead of this week', () => {
    const hours = hoursForPlace({
      regularOpeningHours: weekdayHours,
      currentOpeningHours: {
        periods: [{
          open: { day: 4, hour: 9, minute: 0, date: { year: 2026, month: 12, day: 31 } },
          close: { day: 4, hour: 17, minute: 0, date: { year: 2026, month: 12, day: 31 } },
        }],
      },
    }, '2026-10-28T08:00:00.000Z', 'UTC');
    expect(hours).toBe(weekdayHours);
    expect(hoursNoteForVisit(
      hours,
      '2026-10-28T08:00:00.000Z',
      '2026-10-28T09:30:00.000Z',
      'UTC',
    )).toBe('Opens at 10:00');
  });

  test('a sharp transit difference shows both durations', () => {
    expect(sharpTransitDifference(30, 55)).toBe(true);
    expect(transitNote(30, 55)).toBe('Proposed 30m, Maps ~55m');
    expect(transitNote(45, 48)).toBe('Maps ~48m');
  });

  test('a clear place match prefers the same name', () => {
    const match = clearPlaceMatch('Featherdale Wildlife Park', [
      { displayName: { text: 'Featherdale Sydney Wildlife Park' } },
      { displayName: { text: 'Featherdale Wildlife Park' } },
    ]);
    expect(match.displayName.text).toBe('Featherdale Wildlife Park');
  });

  test('a train leg uses the previous and next places', () => {
    expect(transitEnds([
      { type: 'train', name: 'Train to Featherdale', location: 'Sydney' },
      { type: 'attraction', name: 'Featherdale Wildlife Park', location: 'Doonside' },
    ], 0, 'Sydney')).toEqual({
      origin: 'Sydney',
      destination: 'Doonside',
    });
  });

  test('maps duration reads the shortest route', () => {
    expect(mapsDurationMinutes({
      routes: [{ duration: '3300s' }, { duration: '3600s' }],
    })).toBe(55);
  });

  test('a spent lookup budget leaves the proposal unchanged', async () => {
    const previous = process.env.GOOGLE_MAPS_API_KEY;
    process.env.GOOGLE_MAPS_API_KEY = 'test-maps-key';
    const activities = [
      {
        type: 'attraction',
        name: 'Featherdale Wildlife Park',
        location: 'Doonside',
        durationMinutes: 90,
        startTime: '2026-10-28T11:00:00.000Z',
        endTime: '2026-10-28T12:30:00.000Z',
      },
    ];
    const post = jest.fn();
    try {
      const enriched = await enrichPlanDayActivities(activities, {
        zone: 'UTC',
        destination: 'Sydney',
        budgetMs: 0,
        post,
      });
      expect(enriched).toEqual(activities);
      expect(post).not.toHaveBeenCalled();
    } finally {
      if (previous == null) delete process.env.GOOGLE_MAPS_API_KEY;
      else process.env.GOOGLE_MAPS_API_KEY = previous;
    }
  });

  test('lookup failures leave the proposal unchanged', async () => {
    const previous = process.env.GOOGLE_MAPS_API_KEY;
    process.env.GOOGLE_MAPS_API_KEY = 'test-maps-key';
    const activities = [
      {
        type: 'attraction',
        name: 'Featherdale Wildlife Park',
        location: 'Doonside',
        durationMinutes: 90,
        startTime: '2026-10-28T11:00:00.000Z',
        endTime: '2026-10-28T12:30:00.000Z',
      },
    ];
    try {
      const enriched = await enrichPlanDayActivities(activities, {
        zone: 'UTC',
        destination: 'Sydney',
        post: async () => {
          throw new Error('maps down');
        },
      });
      expect(enriched).toEqual(activities);
    } finally {
      if (previous == null) delete process.env.GOOGLE_MAPS_API_KEY;
      else process.env.GOOGLE_MAPS_API_KEY = previous;
    }
  });

  test('enrichment attaches hours and transit notes', async () => {
    const previous = process.env.GOOGLE_MAPS_API_KEY;
    process.env.GOOGLE_MAPS_API_KEY = 'test-maps-key';
    const activities = [
      {
        type: 'train',
        name: 'Train to Featherdale',
        location: 'Sydney',
        durationMinutes: 30,
        startTime: '2026-10-28T08:00:00.000Z',
        endTime: '2026-10-28T08:30:00.000Z',
      },
      {
        type: 'attraction',
        name: 'Featherdale Wildlife Park',
        location: 'Doonside',
        durationMinutes: 90,
        startTime: '2026-10-28T08:30:00.000Z',
        endTime: '2026-10-28T10:00:00.000Z',
      },
    ];
    try {
      const enriched = await enrichPlanDayActivities(activities, {
        zone: 'UTC',
        destination: 'Sydney',
        post: async (url) => {
          if (url === SEARCH_URL) {
            return {
              status: 200,
              body: {
                places: [{
                  displayName: { text: 'Featherdale Wildlife Park' },
                  regularOpeningHours: weekdayHours,
                }],
              },
            };
          }
          if (url === ROUTES_URL) {
            return { status: 200, body: { routes: [{ duration: '3300s' }] } };
          }
          return { status: 500, body: {} };
        },
      });
      expect(enriched[0].transitNote).toBe('Proposed 30m, Maps ~55m');
      expect(enriched[0].mapsDurationMinutes).toBe(55);
      expect(enriched[0].durationMinutes).toBe(30);
      expect(enriched[1].hoursNote).toBe('Opens at 10:00');
      expect(enriched[1].startTime).toBe('2026-10-28T08:30:00.000Z');
    } finally {
      if (previous == null) delete process.env.GOOGLE_MAPS_API_KEY;
      else process.env.GOOGLE_MAPS_API_KEY = previous;
    }
  });
});
