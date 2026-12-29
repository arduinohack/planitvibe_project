import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/activity_duration_format.dart';

void main() {
  test('durations of 24 hours or less stay hours and minutes', () {
    expect(formatActivityDuration(0), '0:00');
    expect(formatActivityDuration(45), '0:45');
    expect(formatActivityDuration(90), '1:30');
    expect(formatActivityDuration(24 * 60), '24:00');
  });

  test('durations longer than 24 hours use days and omit zero parts', () {
    expect(formatActivityDuration(24 * 60 + 1), '1D 1m');
    expect(formatActivityDuration(2 * 24 * 60 + 15), '2D 15m');
    expect(formatActivityDuration(2 * 24 * 60), '2D');
    expect(formatActivityDuration(3 * 24 * 60 + 10 * 60 + 17), '3D 10h 17m');
    expect(formatActivityDuration(3 * 24 * 60 + 10 * 60), '3D 10h');
  });
}
