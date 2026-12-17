import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  test('Suggest a Place is offered only for the listed activity types', () {
    for (final type in [
      'activity',
      'Activity',
      'attraction',
      'ceremony',
      'dining',
      'reception',
      'tour',
    ]) {
      expect(activityTypeOffersPlaceSuggest(type), isTrue, reason: type);
    }
    for (final type in ['lodging', 'hotel', 'flight', 'drive', 'custom', 'shuttle', '']) {
      expect(activityTypeOffersPlaceSuggest(type), isFalse, reason: type);
    }
  });
}
