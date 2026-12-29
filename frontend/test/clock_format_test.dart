import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/plan.dart';
import 'package:planitvibe_frontend/utils/activity_time.dart';
import 'package:planitvibe_frontend/utils/clock_format.dart';

void main() {
  test('a New York afternoon formats both ways', () {
    final instant = DateTime.utc(2026, 7, 15, 19, 45);
    expect(
      itineraryClockLabel(instant, 'America/New_York', timeFormat: '12'),
      '7/15 3:45 pm',
    );
    expect(
      itineraryClockLabel(instant, 'America/New_York', timeFormat: '24'),
      '7/15 15:45',
    );
    expect(formatClock(0, 0, '12'), '12:00 am');
    expect(formatClock(12, 0, '12'), '12:00 pm');
    expect(formatClock(9, 5, '12'), '9:05 am');
    expect(formatClock(15, 45, '24'), '15:45');
    expect(formatClock(9, 5, '24'), '09:05');
  });

  test('a date more than 12 months ahead includes the year', () {
    final now = DateTime.utc(2026, 12, 29, 15);
    expect(
      itineraryClockLabel(
        DateTime.utc(2027, 12, 29, 15),
        'UTC',
        planTimeZone: 'UTC',
        now: now,
      ),
      '12/29 15:00',
    );
    expect(
      itineraryClockLabel(
        DateTime.utc(2027, 12, 30, 15),
        'UTC',
        planTimeZone: 'UTC',
        now: now,
      ),
      '12/30/27 15:00',
    );
    expect(
      itineraryClockLabel(
        DateTime.utc(2028, 3, 15, 18),
        'UTC',
        planTimeZone: 'UTC',
        now: now,
      ),
      '3/15/28 18:00',
    );
    expect(
      itineraryClockLabel(
        DateTime.utc(2026, 6, 1, 12),
        'UTC',
        planTimeZone: 'UTC',
        now: now,
      ),
      '6/1 12:00',
    );
  });

  test('the 12-month check uses today in the plan time zone', () {
    // 2026-12-30 02:00 UTC is still 2026-12-29 in Los Angeles.
    final now = DateTime.utc(2026, 12, 30, 2);
    expect(
      itineraryClockLabel(
        DateTime.utc(2027, 12, 30, 20),
        'UTC',
        planTimeZone: 'America/Los_Angeles',
        now: now,
      ),
      '12/30/27 20:00',
    );
    expect(
      itineraryClockLabel(
        DateTime.utc(2027, 12, 30, 20),
        'UTC',
        planTimeZone: 'UTC',
        now: now,
      ),
      '12/30 20:00',
    );
  });

  test('a missing plan time format stays 24-hour', () {
    final plan = Plan.fromJson({
      '_id': 'plan-1',
      'type': 'trip',
      'name': 'Paris',
      'ownerId': 'user-1',
    });
    expect(plan.timeFormat, '24');
    expect(
      Plan.fromJson({
        '_id': 'plan-2',
        'type': 'trip',
        'name': 'Noon',
        'ownerId': 'user-1',
        'timeFormat': '12',
      }).timeFormat,
      '12',
    );
  });
}
