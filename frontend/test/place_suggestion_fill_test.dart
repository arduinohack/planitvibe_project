import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/place_suggestion_fill.dart';

void main() {
  test('a selected place writes the display name into Location', () {
    final filled = fillActivityFromSuggestion(
      currentName: 'Dinner',
      currentLocation: 'Old street',
      currentDetails: 'Window seat',
      placeName: 'Cafe Paris',
      address: 'Paris, France',
      placeId: 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8',
      summary: 'A small cafe.',
    );

    expect(filled.name, 'Cafe Paris');
    expect(filled.location, 'Cafe Paris');
    expect(filled.setLocation, isTrue);
    expect(filled.googlePlaceId, 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8');
    expect(filled.details, 'Window seat\nA small cafe.');
  });

  test('a blank summary does not change details', () {
    final filled = fillActivityFromSuggestion(
      currentName: 'Dinner',
      currentLocation: 'Old street',
      currentDetails: 'Window seat',
      placeName: 'Cafe Paris',
      address: '',
      placeId: 'place-1',
      summary: '   ',
    );

    expect(filled.details, 'Window seat');
    expect(filled.setLocation, isTrue);
    expect(filled.location, 'Cafe Paris');
  });

  test('an empty display name uses the formatted address', () {
    final filled = fillActivityFromSuggestion(
      currentName: 'Dinner',
      currentLocation: 'Old street',
      currentDetails: 'Window seat',
      placeName: '  ',
      address: 'Paris, France',
      placeId: 'place-1',
      summary: '',
    );

    expect(filled.name, 'Dinner');
    expect(filled.location, 'Paris, France');
    expect(filled.setLocation, isTrue);
  });

  test('a suggestion with no name or address leaves Location', () {
    final filled = fillActivityFromSuggestion(
      currentName: 'Dinner',
      currentLocation: 'Old street',
      currentDetails: 'Window seat',
      placeName: '',
      address: '',
      placeId: 'place-1',
      summary: '',
    );

    expect(filled.location, 'Old street');
    expect(filled.setLocation, isFalse);
    expect(filled.googlePlaceId, 'place-1');
  });
}
