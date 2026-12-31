import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  test('guests do not see activity select mode', () {
    expect(
      activitySelectVisible(
        storedRole: 'Guest',
        trialReadOnly: false,
        readOnly: false,
      ),
      isFalse,
    );
    expect(
      activitySelectVisible(
        storedRole: 'Owner',
        trialReadOnly: false,
        readOnly: false,
      ),
      isTrue,
    );
    expect(
      activitySelectVisible(
        storedRole: 'Collaborator',
        trialReadOnly: false,
        readOnly: false,
      ),
      isTrue,
    );
  });

  test('linked activities cannot be selected for delete', () {
    expect(
      activityCanSelectForDelete(canChange: true, linked: true),
      isFalse,
    );
    expect(
      activityCanSelectForDelete(canChange: true, linked: false),
      isTrue,
    );
    expect(
      activityCanSelectForDelete(canChange: false, linked: false),
      isFalse,
    );
  });

  test('delete confirmation names the selected count', () {
    expect(deleteActivitiesConfirmText(1), 'Delete 1 activity?');
    expect(deleteActivitiesConfirmText(3), 'Delete 3 activities?');
  });
}
