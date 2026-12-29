import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/google_calendar_copy.dart';

void main() {
  test('privacy copy matches the calendar free/busy wording', () {
    expect(
      googleCalendarBusyOnlyCopy,
      'We only see busy times, not what you are doing.',
    );
    expect(googleCalendarDisconnectCopy, 'You can disconnect at any time.');
    expect(
      googleCalendarOrganizersCopy,
      'Only organizers of plans you belong to can request free/busy.',
    );
    expect(googleCalendarConnectLabel, 'Connect Google Calendar');
    expect(findGoodStartDatesLabel, 'Find good start dates');
  });
}
