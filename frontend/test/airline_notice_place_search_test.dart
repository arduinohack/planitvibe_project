import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  test('an applied notice puts only the departure in Search places', () {
    expect(
      placeSearchTextFromNoticeLeg(origin: 'Atlanta', destination: 'Hayden'),
      'Atlanta',
    );
    expect(
      placeSearchTextFromNoticeLeg(origin: 'Hayden', destination: 'Atlanta'),
      'Hayden',
    );
  });

  test('an empty departure leaves Search places unchanged', () {
    expect(
      placeSearchTextFromNoticeLeg(origin: '  ', destination: 'Hayden'),
      isNull,
    );
  });
}
