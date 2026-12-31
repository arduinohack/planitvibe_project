import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  test('activity type choices are A to Z and drive stays Drive', () {
    expect(activityTypeLabel('drive'), 'Drive');
    expect(activityTypeLabel('car'), 'Drive');
    final choices = activityTypeChoices('drive');
    expect(
      [for (final type in choices) activityTypeLabel(type)],
      [
        'Activity',
        'Attraction',
        'Boating',
        'Car Service',
        'Ceremony',
        'Cruise',
        'Custom',
        'Dining',
        'Drive',
        'Ferry',
        'Flight',
        'Hotel/Lodging',
        'Public Transport',
        'Reception',
        'Shuttle',
        'Tour',
        'Train',
        'Walking/Cycling',
      ],
    );
    expect(choices, contains('drive'));
    expect(choices, contains('car_service'));
    expect(choices, contains('public_transport'));
    expect(choices, contains('walking_or_cycling'));
    expect(choices, isNot(contains('car')));
    expect(activityTypeLabel('public_transport'), 'Public Transport');
    expect(activityTypeLabel('walking_or_cycling'), 'Walking/Cycling');
    expect(activityTypeLabel('lodging'), 'Hotel/Lodging');
    expect(activityTypeLabel('hotel'), 'Hotel/Lodging');
    expect(choices, contains('lodging'));
    expect(choices, isNot(contains('hotel')));
    expect(activityTypeLabel('boating'), 'Boating');
    expect(choices, contains('boating'));
    expect(activityTypeLabel('ferry'), 'Ferry');
    expect(choices, contains('ferry'));
    expect(activityTypeFieldSet('ferry'), activityTypeFieldSet('boating'));
    expect(activityTypeFieldSet('ferry'), isNot(contains('serviceProvider')));
    expect(activityTypeFieldSet('ferry'), isNot(contains('roomNumber')));
    expect(activityTypeFieldSet('ferry'), isNot(contains('legs')));
    expect(
      activityTypeFieldSet('boating'),
      {
        ...activityTypeFieldSet('drive'),
        'origin',
        'destination',
        'originTimeZone',
        'destinationTimeZone',
        'originGooglePlaceId',
        'destinationGooglePlaceId',
      },
    );
    expect(activityTypeFieldSet('drive'), isNot(contains('origin')));
    expect(activityTypeFieldSet('drive'), isNot(contains('originTimeZone')));
    expect(activityTypeFieldSet('public_transport'), isNot(contains('origin')));
    expect(activityTypeFieldSet('public_transport'), isNot(contains('destination')));
    expect(activityTypeFieldSet('walking_or_cycling'), isNot(contains('destinationTimeZone')));
    expect(activityTypeFieldSet('walking_or_cycling'), isNot(contains('origin')));
    expect(activityTypeFieldSet('dining'), isNot(contains('origin')));
    expect(activityTypeFieldSet('lodging'), isNot(contains('originTimeZone')));
    expect(activityTypeFieldSet('lodging'), contains('ignoreOverlaps'));
    expect(activityTypeFieldSet('cruise'), contains('ignoreOverlaps'));
    expect(activityTypeFieldSet('dining'), isNot(contains('ignoreOverlaps')));
    expect(activityTypeFieldSet('activity'), containsAll(['location', 'googlePlaceId', 'links']));
    expect(activityTypeFieldSet('dining'), contains('links'));
    expect(activityTypeFieldSet('dining'), containsAll(['location', 'googlePlaceId']));
    expect(activityTypeFieldSet('custom'), containsAll(['location', 'googlePlaceId']));
    expect(activityTypeLabel('activity'), 'Activity');
    expect(choices, contains('activity'));
    expect(activityTypeFieldSet('train'), containsAll([
      'origin',
      'destination',
      'originTimeZone',
      'destinationTimeZone',
      'originGooglePlaceId',
      'destinationGooglePlaceId',
      'serviceProvider',
    ]));
    expect(activityTypeFieldSet('train'), isNot(contains('route')));
    expect(activityTypeFieldSet('train'), isNot(contains('legs')));
    expect(activityTypeFieldSet('train'), isNot(contains('originCountry')));
    expect(activityTypeFieldSet('train'), isNot(contains('location')));
    expect(activityTypeFieldSet('train_ferry'), activityTypeFieldSet('train'));
    expect(activityTypeFieldSet('shuttle'), contains('route'));
    expect(activityTypeFieldSet('shuttle'), isNot(contains('originTimeZone')));
    expect(activityTypeFieldSet('cruise'), contains('route'));
    expect(activityTypeFieldSet('cruise'), isNot(contains('originTimeZone')));
    expect(activityTypeFieldSet('boating'), isNot(contains('roomNumber')));
    expect(activityTypeFieldSet('boating'), isNot(contains('route')));
    expect(activityTypeFieldSet('boating'), isNot(contains('legs')));
    expect(activityTypeFieldSet('flight'), contains('legs'));
    expect(activityTypeFieldSet('flight'), isNot(contains('origin')));
    expect(activityTypeLabel('train'), 'Train');
    expect(activityTypeLabel('train_ferry'), 'Train');
    expect(choices, contains('train'));
    expect(choices, isNot(contains('train_ferry')));
    expect(choices, contains('ferry'));
  });

  test('an unknown stored type stays first and is not renamed', () {
    expect(activityTypeChoices('balloon').first, 'balloon');
    expect(activityTypeLabel('balloon'), 'balloon');
  });
}
