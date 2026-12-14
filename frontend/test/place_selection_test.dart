import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  test('selecting a result stores the Place ID and the Google name', () {
    final selection = applyPlaceSelection(
      placeId: '  ChIJISz8NjyuEmsRFTQ9Iw7Ear8  ',
      name: 'Cafe Paris',
    );

    expect(selection.googlePlaceId, 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8');
    expect(selection.placeName, 'Cafe Paris');
    expect(
      selectedPlaceLabel(
        placeName: selection.placeName,
        placeId: selection.googlePlaceId,
      ),
      'Cafe Paris',
    );
  });

  test('a chosen place name stays separate from the typed location', () {
    final selection = applyPlaceSelection(
      placeId: 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8',
      name: 'Cafe Paris',
    );

    expect(selection.googlePlaceId, 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8');
    expect(selection.placeName, 'Cafe Paris');
    expect(selection.placeName, isNot('Harbor lunch'));
  });

  test('Search Places opens with the Location text', () {
    expect(placeSearchOpeningQuery(' Seligman, AZ '), 'Seligman, AZ');
    expect(placeSearchOpeningQuery('   '), '');
  });

  test('a blank place name does not show the Place ID', () {
    final selection = applyPlaceSelection(
      placeId: 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8',
      name: '  ',
    );

    expect(selection.googlePlaceId, 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8');
    expect(selection.placeName, isEmpty);
    expect(
      selectedPlaceLabel(
        placeName: selection.placeName,
        placeId: selection.googlePlaceId,
      ),
      'Selected place',
    );
  });
}
