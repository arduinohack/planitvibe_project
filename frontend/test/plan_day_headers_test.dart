import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/models/plan.dart';
import 'package:planitvibe_frontend/utils/activity_time.dart';

Activity _located({
  required String name,
  DateTime? start,
  DateTime? end,
  ActivityType type = ActivityType.activity,
  String typeLabel = '',
  String googlePlaceId = '',
  String endTimeZone = '',
  List<FlightLeg> legs = const [],
}) {
  return Activity(
    planId: 'plan-1',
    name: name,
    startTime: start,
    endTime: end,
    type: type,
    typeLabel: typeLabel,
    googlePlaceId: googlePlaceId,
    endTimeZone: endTimeZone,
    legs: legs,
  );
}

FlightLeg _leg(DateTime? departure, String destinationTimeZone) {
  return FlightLeg(
    departure: departure,
    destinationTimeZone: destinationTimeZone,
  );
}

void main() {
  test('the first activity date is day 1 and six days later is day 7', () {
    final headers = planItineraryDayHeaders(
      [
        DateTime.utc(2026, 10, 5, 15),
        DateTime.utc(2026, 10, 11, 9),
      ],
      planTimeZone: 'UTC',
    );

    expect(headers, ['Day 1 · Mon 5-Oct', 'Day 7 · Sun 11-Oct']);
  });

  test('a gap is the calendar span, not the count of days with activities', () {
    final headers = planItineraryDayHeaders(
      [
        DateTime.utc(2026, 10, 1, 8),
        DateTime.utc(2026, 10, 3, 8),
        DateTime.utc(2026, 10, 6, 8),
      ],
      planTimeZone: 'UTC',
    );

    expect(headers, [
      'Day 1 · Thu 1-Oct',
      'Day 3 · Sat 3-Oct',
      'Day 6 · Tue 6-Oct',
    ]);
  });

  test('the same calendar day keeps the same number and one header', () {
    final headers = planItineraryDayHeaders(
      [
        DateTime.utc(2026, 10, 5, 9),
        DateTime.utc(2026, 10, 5, 18),
        DateTime.utc(2026, 10, 8, 9),
        DateTime.utc(2026, 10, 5, 12),
      ],
      planTimeZone: 'UTC',
    );

    expect(headers, [
      'Day 1 · Mon 5-Oct',
      null,
      'Day 4 · Thu 8-Oct',
      'Day 1 · Mon 5-Oct',
    ]);
  });

  test('the plan time zone chooses the calendar date', () {
    final headers = planItineraryDayHeaders(
      [
        DateTime.utc(2026, 10, 11, 2),
        DateTime.utc(2026, 10, 11, 18),
        DateTime.utc(2026, 10, 17, 2),
      ],
      planTimeZone: 'America/Los_Angeles',
    );

    expect(headers, [
      'Day 1 · Sat 10-Oct',
      'Day 2 · Sun 11-Oct',
      'Day 7 · Fri 16-Oct',
    ]);
  });

  test('an empty plan time zone uses the given device time zone', () {
    final headers = planItineraryDayHeaders(
      [
        DateTime.utc(2026, 10, 11, 2),
        DateTime.utc(2026, 10, 17, 2),
      ],
      planTimeZone: '   ',
      deviceTimeZone: 'America/Los_Angeles',
    );

    expect(headers, [
      'Day 1 · Sat 10-Oct',
      'Day 7 · Fri 16-Oct',
    ]);
  });

  test('4pm Alaska on July 13 stays day 1 when the plan zone is Eastern', () {
    final first = instantFromWall(
      year: 2026,
      month: 7,
      day: 13,
      hour: 9,
      minute: 0,
      zone: 'America/New_York',
    );
    final alaska = instantFromWall(
      year: 2026,
      month: 7,
      day: 13,
      hour: 16,
      minute: 0,
      zone: 'America/Anchorage',
    );

    expect(alaska.toUtc(), DateTime.utc(2026, 7, 14));
    expect(
      planItineraryDayHeaders(
        [first, alaska],
        planTimeZone: 'America/New_York',
      ),
      ['Day 1 · Mon 13-Jul', null],
    );
    expect(
      planItineraryDayHeaders(
        [first, alaska],
        planTimeZone: 'UTC',
      ),
      ['Day 1 · Mon 13-Jul', 'Day 2 · Tue 14-Jul'],
    );
  });

  test('a missing plan time zone uses the device zone, not the UTC date', () {
    final plan = Plan.fromJson({
      '_id': 'plan-1',
      'type': 'trip',
      'name': 'July',
    });
    expect(plan.timeZone, isEmpty);

    final alaska = instantFromWall(
      year: 2026,
      month: 7,
      day: 13,
      hour: 16,
      minute: 0,
      zone: 'America/Anchorage',
    );
    final headers = planItineraryDayHeaders(
      [alaska],
      planTimeZone: plan.timeZone,
      deviceTimeZone: 'America/New_York',
    );

    expect(headers, ['Day 1 · Mon 13-Jul']);
  });

  test('a start with no time stays day 1 until a date exists', () {
    final headers = planItineraryDayHeaders(
      [null, DateTime.utc(2026, 10, 5, 9)],
      planTimeZone: 'UTC',
    );

    expect(headers, ['Day 1', 'Day 1 · Mon 5-Oct']);
  });

  test('the span keeps every calendar day through the latest end', () {
    final days = planItinerarySpan(
      starts: [
        DateTime.utc(2026, 10, 1, 8),
        DateTime.utc(2026, 10, 4, 8),
      ],
      ends: [
        DateTime.utc(2026, 10, 1, 12),
        DateTime.utc(2026, 10, 6, 8),
      ],
      planTimeZone: 'UTC',
    );

    expect(
      days.map((day) => day.label).toList(),
      [
        'Day 1 · Thu 1-Oct',
        'Day 2 · Fri 2-Oct',
        'Day 3 · Sat 3-Oct',
        'Day 4 · Sun 4-Oct',
        'Day 5 · Mon 5-Oct',
        'Day 6 · Tue 6-Oct',
      ],
    );
    final indexes = planItineraryDayIndexes(
      starts: [
        DateTime.utc(2026, 10, 1, 8),
        DateTime.utc(2026, 10, 4, 8),
      ],
      days: days,
      planTimeZone: 'UTC',
    );
    expect(indexes[0], [0]);
    expect(indexes[1], isEmpty);
    expect(indexes[2], isEmpty);
    expect(indexes[3], [1]);
    expect(indexes[5], isEmpty);
  });

  test('a day more than 12 months ahead shows dd-mmm-yy', () {
    final now = DateTime.utc(2026, 12, 29, 12);
    expect(
      planItineraryDayHeaders(
        [DateTime.utc(2027, 12, 29, 9)],
        planTimeZone: 'UTC',
        now: now,
      ),
      ['Day 1 · Wed 29-Dec'],
    );
    expect(
      planItineraryDayHeaders(
        [DateTime.utc(2028, 3, 15, 9)],
        planTimeZone: 'UTC',
        now: now,
      ),
      ['Day 1 · Wed 15-Mar-28'],
    );
    final days = planItinerarySpan(
      starts: [DateTime.utc(2028, 3, 15, 9)],
      ends: [DateTime.utc(2028, 3, 15, 12)],
      planTimeZone: 'UTC',
      now: now,
    );
    expect(days.single.label, 'Day 1 · Wed 15-Mar-28');
  });

  test('the date has no leading zero and a three-letter month', () {
    final headers = planItineraryDayHeaders(
      [DateTime.utc(2026, 9, 7, 9)],
      planTimeZone: 'UTC',
    );

    expect(headers, ['Day 1 · Mon 7-Sep']);
  });

  test('midnight in the location zone starts the next day', () {
    // 13:00 UTC is 22:00 in Tokyo. 15:30 UTC is 00:30 the next Tokyo date.
    // Both instants are still 10 Oct in the plan zone.
    final starts = [
      DateTime.utc(2026, 10, 10, 13),
      DateTime.utc(2026, 10, 10, 15, 30),
    ];
    expect(
      planItineraryDayHeaders(starts, planTimeZone: 'UTC'),
      ['Day 1 · Sat 10-Oct', null],
    );

    const zones = ['Asia/Tokyo', 'Asia/Tokyo'];
    final headers = planItineraryDayHeaders(
      starts,
      planTimeZone: 'UTC',
      locationTimeZones: zones,
    );
    expect(headers, ['Day 1 · Sat 10-Oct', 'Day 2 · Sun 11-Oct']);

    final days = planItinerarySpan(
      starts: starts,
      ends: starts,
      planTimeZone: 'UTC',
      locationTimeZones: zones,
    );
    expect(days.map((day) => day.label).toList(), headers);
    expect(
      planItineraryDayIndexes(
        starts: starts,
        days: days,
        planTimeZone: 'UTC',
        locationTimeZones: zones,
      ),
      [
        [0],
        [1],
      ],
    );
  });

  test('a blank location zone falls back to the plan zone for that activity', () {
    final headers = planItineraryDayHeaders(
      [
        DateTime.utc(2026, 10, 10, 15),
        DateTime.utc(2026, 10, 10, 15, 30),
      ],
      planTimeZone: 'UTC',
      locationTimeZones: ['   ', 'Asia/Tokyo'],
    );

    expect(headers, ['Day 1 · Sat 10-Oct', 'Day 2 · Sun 11-Oct']);
  });

  test('six days later in the location zone is day 7', () {
    final headers = planItineraryDayHeaders(
      [
        DateTime.utc(2026, 10, 10, 13),
        DateTime.utc(2026, 10, 16, 3),
      ],
      planTimeZone: 'UTC',
      locationTimeZones: ['Asia/Tokyo', 'Asia/Tokyo'],
    );

    expect(headers, ['Day 1 · Sat 10-Oct', 'Day 7 · Fri 16-Oct']);
  });

  test('an end in the location zone extends the span', () {
    final days = planItinerarySpan(
      starts: [DateTime.utc(2026, 10, 10, 13)],
      ends: [DateTime.utc(2026, 10, 11, 16)],
      planTimeZone: 'UTC',
      locationTimeZones: const ['Asia/Tokyo'],
    );

    expect(
      days.map((day) => day.label).toList(),
      [
        'Day 1 · Sat 10-Oct',
        'Day 2 · Sun 11-Oct',
        'Day 3 · Mon 12-Oct',
      ],
    );
  });

  test('a later local date before day 1 keeps its own number', () {
    final starts = [
      DateTime.utc(2026, 10, 12, 12),
      DateTime.utc(2026, 10, 10, 15),
    ];
    const zones = ['UTC', 'Asia/Tokyo'];
    final headers = planItineraryDayHeaders(
      starts,
      planTimeZone: 'America/New_York',
      locationTimeZones: zones,
    );
    final days = planItinerarySpan(
      starts: starts,
      ends: starts,
      planTimeZone: 'America/New_York',
      locationTimeZones: zones,
    );

    expect(headers, ['Day 1 · Mon 12-Oct', 'Day 0 · Sun 11-Oct']);
    expect(days.map((day) => day.label).toList(), [
      'Day 0 · Sun 11-Oct',
      'Day 1 · Mon 12-Oct',
    ]);
    expect(
      planItineraryDayIndexes(
        starts: starts,
        days: days,
        planTimeZone: 'America/New_York',
        locationTimeZones: zones,
      ),
      [
        [1],
        [0],
      ],
    );
  });

  test('the same location date groups activities that are not contiguous', () {
    final starts = [
      DateTime.utc(2026, 10, 10, 13),
      DateTime.utc(2026, 10, 11, 2),
      DateTime.utc(2026, 10, 10, 14),
    ];
    const zones = ['Asia/Tokyo', 'Asia/Tokyo', 'Asia/Tokyo'];
    final days = planItinerarySpan(
      starts: starts,
      ends: starts,
      planTimeZone: 'UTC',
      locationTimeZones: zones,
    );

    expect(
      planItineraryDayIndexes(
        starts: starts,
        days: days,
        planTimeZone: 'UTC',
        locationTimeZones: zones,
      ),
      [
        [0, 2],
        [1],
      ],
    );
  });

  test('a flight uses the destination zone of the leg that contains the start', () {
    final betweenStart = DateTime.utc(2026, 10, 11, 9);
    final between = _located(
      name: 'Connection',
      start: betweenStart,
      type: ActivityType.flight,
      endTimeZone: 'Asia/Tokyo',
      legs: [
        _leg(DateTime.utc(2026, 10, 11, 8), 'Pacific/Honolulu'),
        _leg(DateTime.utc(2026, 10, 11, 12), 'Asia/Tokyo'),
      ],
    );
    expect(activityLocationTimeZone(between, 'UTC'), 'Pacific/Honolulu');
    expect(
      planItineraryDayHeaders(
        [betweenStart],
        planTimeZone: 'UTC',
        locationTimeZones: [activityLocationTimeZone(between, 'UTC')],
      ),
      ['Day 1 · Sat 10-Oct'],
    );

    final after = _located(
      name: 'After',
      start: DateTime.utc(2026, 10, 11, 18),
      type: ActivityType.flight,
      endTimeZone: 'Europe/Paris',
      legs: [
        _leg(DateTime.utc(2026, 10, 11, 8), 'Europe/Paris'),
        _leg(DateTime.utc(2026, 10, 11, 12), 'Asia/Tokyo'),
      ],
    );
    expect(activityLocationTimeZone(after, 'UTC'), 'Asia/Tokyo');
    expect(after.startTime, DateTime.utc(2026, 10, 11, 18));
    expect(
      planItineraryDayHeaders(
        [after.startTime],
        planTimeZone: 'UTC',
        locationTimeZones: [activityLocationTimeZone(after, 'UTC')],
      ),
      ['Day 1 · Mon 12-Oct'],
    );

    final before = _located(
      name: 'Before',
      start: DateTime.utc(2026, 10, 11, 1),
      type: ActivityType.flight,
      legs: [
        _leg(DateTime.utc(2026, 10, 11, 8), 'Pacific/Honolulu'),
        _leg(DateTime.utc(2026, 10, 11, 12), 'Asia/Tokyo'),
      ],
    );
    expect(activityLocationTimeZone(before, 'UTC'), 'Pacific/Honolulu');
  });

  test('a start after every leg uses the last leg', () {
    final activity = _located(
      name: 'Flight',
      start: DateTime.utc(2026, 10, 11, 18),
      type: ActivityType.flight,
      legs: [
        _leg(DateTime.utc(2026, 10, 11, 8), 'Europe/Paris'),
        _leg(null, 'Asia/Tokyo'),
      ],
    );

    expect(activityLocationTimeZone(activity, 'UTC'), 'Asia/Tokyo');
  });

  test('a selected place zone wins over flight legs', () {
    final start = DateTime.utc(2026, 10, 11, 18);
    final activity = _located(
      name: 'Flight',
      start: start,
      type: ActivityType.flight,
      googlePlaceId: 'place-1',
      endTimeZone: 'Pacific/Honolulu',
      legs: [
        _leg(DateTime.utc(2026, 10, 11, 12), 'Asia/Tokyo'),
      ],
    );

    expect(activityLocationTimeZone(activity, 'UTC'), 'Pacific/Honolulu');
    expect(
      planItineraryDayHeaders(
        [start],
        planTimeZone: 'UTC',
        locationTimeZones: [activityLocationTimeZone(activity, 'UTC')],
      ),
      ['Day 1 · Sun 11-Oct'],
    );
  });

  test('train, shuttle, and cruise use the leg destination zone', () {
    final start = DateTime.utc(2026, 10, 11, 18);
    final legs = [
      _leg(DateTime.utc(2026, 10, 11, 12), 'Asia/Tokyo'),
    ];

    expect(
      activityLocationTimeZone(
        _located(name: 'Train', start: start, typeLabel: 'train', legs: legs),
        'UTC',
      ),
      'Asia/Tokyo',
    );
    expect(
      activityLocationTimeZone(
        _located(
          name: 'Train ferry',
          start: start,
          type: ActivityType.train,
          legs: legs,
        ),
        'UTC',
      ),
      'Asia/Tokyo',
    );
    expect(
      activityLocationTimeZone(
        _located(
          name: 'Shuttle',
          start: start,
          type: ActivityType.shuttle,
          legs: legs,
        ),
        'UTC',
      ),
      'Asia/Tokyo',
    );
    expect(
      activityLocationTimeZone(
        _located(
          name: 'Cruise',
          start: start,
          type: ActivityType.cruise,
          legs: legs,
        ),
        'UTC',
      ),
      'Asia/Tokyo',
    );
  });

  test('a non-travel activity uses its end zone, then the plan zone', () {
    final zoned = _located(
      name: 'Dinner',
      start: DateTime.utc(2026, 10, 10, 15, 30),
      endTimeZone: 'Asia/Tokyo',
    );
    expect(activityLocationTimeZone(zoned, 'UTC'), 'Asia/Tokyo');
    expect(
      planItineraryDayHeaders(
        [zoned.startTime],
        planTimeZone: 'UTC',
        locationTimeZones: [activityLocationTimeZone(zoned, 'UTC')],
      ),
      ['Day 1 · Sun 11-Oct'],
    );

    final plain = _located(
      name: 'Walk',
      start: DateTime.utc(2026, 10, 11, 2),
    );
    expect(
      activityLocationTimeZone(plain, 'America/Los_Angeles'),
      'America/Los_Angeles',
    );
    expect(
      planItineraryDayHeaders(
        [plain.startTime],
        planTimeZone: 'America/Los_Angeles',
        locationTimeZones: [
          activityLocationTimeZone(plain, 'America/Los_Angeles'),
        ],
      ),
      ['Day 1 · Sat 10-Oct'],
    );
  });
}
