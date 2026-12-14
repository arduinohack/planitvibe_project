import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/activity_time.dart';
import 'package:planitvibe_frontend/utils/clock_format.dart';
import 'package:planitvibe_frontend/utils/plan_pdf.dart';

void main() {
  test('a known UTC instant formats as 12-hour in the zone', () {
    expect(formatClock12(9, 5), '9:05 am');
    expect(formatClock12(15, 45), '3:45 pm');
    expect(formatClock12(0, 0), '12:00 am');
    expect(formatClock12(12, 0), '12:00 pm');

    final afternoon = DateTime.parse('2026-07-15T19:45:00Z');
    expect(itineraryClockLabel(afternoon, 'America/New_York'), '7/15 3:45 pm');
    expect(
      weatherForecastNote(afternoon, 'America/New_York'),
      startsWith('Weather forecast as of 07/15/26 3:45 pm'),
    );

    final midnight = DateTime.parse('2026-01-15T05:00:00Z');
    expect(itineraryClockLabel(midnight, 'America/New_York'), '1/15 12:00 am');

    expect(formatDatedClock(DateTime(2026, 7, 15, 15, 45)), '2026-07-15 3:45 pm');
    expect(
      tryParseDatedClock('2026-07-15 3:45 pm'),
      DateTime(2026, 7, 15, 15, 45),
    );
    expect(tryParseDatedClock('2026-07-15 12:00 am'), DateTime(2026, 7, 15));
    expect(tryParseDatedClock('2026-07-15 12:00 pm'), DateTime(2026, 7, 15, 12));
  });
}
