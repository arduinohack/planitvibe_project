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
        'Flight',
        'Hotel/Lodging',
        'Public Transport',
        'Reception',
        'Shuttle',
        'Tour',
        'Train/Ferry',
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
    expect(
      activityTypeFieldSet('boating'),
      {
        ...activityTypeFieldSet('drive'),
        'origin',
        'destination',
        'originTimeZone',
        'destinationTimeZone',
      },
    );
    expect(activityTypeFieldSet('drive'), isNot(contains('origin')));
    expect(activityTypeFieldSet('drive'), isNot(contains('originTimeZone')));
    expect(activityTypeFieldSet('public_transport'), isNot(contains('origin')));
    expect(activityTypeFieldSet('walking_or_cycling'), isNot(contains('destinationTimeZone')));
    expect(activityTypeFieldSet('train_ferry'), contains('route'));
    expect(activityTypeFieldSet('train_ferry'), isNot(contains('originTimeZone')));
    expect(activityTypeFieldSet('boating'), isNot(contains('roomNumber')));
    expect(activityTypeFieldSet('boating'), isNot(contains('route')));
    expect(activityTypeFieldSet('boating'), isNot(contains('legs')));
    expect(activityTypeFieldSet('flight'), contains('legs'));
    expect(activityTypeLabel('train_ferry'), 'Train/Ferry');
    expect(choices, contains('train_ferry'));
    expect(choices, isNot(contains('train')));
  });

  test('an unknown stored type stays first and is not renamed', () {
    expect(activityTypeChoices('balloon').first, 'balloon');
    expect(activityTypeLabel('balloon'), 'balloon');
  });
}
