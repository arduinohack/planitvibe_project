import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/activity_time.dart';
import 'package:planitvibe_frontend/utils/plan_day_times.dart';

void main() {
  final dayStart = DateTime.utc(2026, 10, 28, 9);

  test('included activities chain start and end from the day start', () {
    final clocks = chainPlanDayClocks(
      dayStart: dayStart,
      items: const [
        PlanDayClockInput(included: true, durationMinutes: 45),
        PlanDayClockInput(included: true, durationMinutes: 120),
      ],
    );
    expect(clocks[0]!.start, DateTime.utc(2026, 10, 28, 9));
    expect(clocks[0]!.end, DateTime.utc(2026, 10, 28, 9, 45));
    expect(clocks[1]!.start, DateTime.utc(2026, 10, 28, 9, 45));
    expect(clocks[1]!.end, DateTime.utc(2026, 10, 28, 11, 45));
  });

  test('a duration edit keeps the start and moves the end', () {
    final clocks = chainPlanDayClocks(
      dayStart: dayStart,
      items: const [
        PlanDayClockInput(included: true, durationMinutes: 30),
        PlanDayClockInput(included: true, durationMinutes: 120),
      ],
    );
    expect(clocks[0]!.start, dayStart);
    expect(clocks[0]!.end, DateTime.utc(2026, 10, 28, 9, 30));
    expect(clocks[1]!.start, DateTime.utc(2026, 10, 28, 9, 30));
    expect(clocks[1]!.end, DateTime.utc(2026, 10, 28, 11, 30));
  });

  test('an unchecked activity does not move the next included start', () {
    final clocks = chainPlanDayClocks(
      dayStart: dayStart,
      items: const [
        PlanDayClockInput(included: true, durationMinutes: 45),
        PlanDayClockInput(included: false, durationMinutes: 120),
        PlanDayClockInput(included: true, durationMinutes: 60),
      ],
    );
    expect(clocks[1]!.start, DateTime.utc(2026, 10, 28, 9, 45));
    expect(clocks[1]!.end, DateTime.utc(2026, 10, 28, 11, 45));
    expect(clocks[2]!.start, DateTime.utc(2026, 10, 28, 9, 45));
    expect(clocks[2]!.end, DateTime.utc(2026, 10, 28, 10, 45));
  });

  test('review clocks use the plan zone and 12-hour setting', () {
    expect(
      itineraryClockLabel(
        DateTime.utc(2026, 10, 28, 9),
        'Australia/Sydney',
        timeFormat: '12',
        planTimeZone: 'Australia/Sydney',
      ),
      '10/28 8:00 pm',
    );
    expect(
      itineraryClockLabel(
        DateTime.utc(2026, 10, 28, 9, 45),
        'Australia/Sydney',
        timeFormat: '24',
        planTimeZone: 'Australia/Sydney',
      ),
      '10/28 20:45',
    );
  });
}
