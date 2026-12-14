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
