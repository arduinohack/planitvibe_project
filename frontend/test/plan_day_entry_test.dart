import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  test('guests do not see Plan a day', () {
    expect(
      planDayEntryVisible(storedRole: 'Guest', trialReadOnly: false),
      isFalse,
    );
    expect(
      planDayEntryVisible(storedRole: null, trialReadOnly: false),
      isFalse,
    );
    expect(
      planDayEntryVisible(storedRole: 'Owner', trialReadOnly: false),
      isTrue,
    );
    expect(
      planDayEntryVisible(storedRole: 'Collaborator', trialReadOnly: false),
      isTrue,
    );
    expect(
      planDayEntryVisible(storedRole: 'Owner', trialReadOnly: true),
      isFalse,
    );
  });
}
