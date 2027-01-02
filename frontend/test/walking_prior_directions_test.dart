import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  Activity walk({
    String id = 'walk-1',
    String location = 'Riverside Park',
    String placeId = 'place-park',
  }) {
    return Activity(
      id: id,
      planId: 'plan',
      name: 'Riverside walk',
      type: ActivityType.walkingOrCycling,
      typeLabel: 'walking_or_cycling',
      location: location,
      googlePlaceId: placeId,
    );
  }

  Activity train({
    String id = 'train-1',
    String destination = 'Union Station',
    String destinationPlaceId = 'place-union',
  }) {
    return Activity(
      id: id,
      planId: 'plan',
      name: 'Northeast Regional',
      type: ActivityType.train,
      typeLabel: 'train',
      origin: 'Penn Station',
      destination: destination,
      originGooglePlaceId: 'place-penn',
      destinationGooglePlaceId: destinationPlaceId,
    );
  }

  test('walking directions start from a train arrival Place ID', () {
    final arrival = train();
    final uri = activityMapIconUri(walk(), originStop: arrival);
    expect(uri, isNotNull);
    expect(uri!.path, '/maps/dir/');
    expect(uri.queryParameters['travelmode'], 'walking');
    expect(uri.queryParameters['origin'], 'Union Station');
    expect(uri.queryParameters['origin_place_id'], 'place-union');
    expect(uri.queryParameters['destination'], 'Riverside Park');
    expect(uri.queryParameters['destination_place_id'], 'place-park');
  });

  test('walking directions start from a text-only previous place', () {
    final museum = Activity(
      id: 'museum-1',
      planId: 'plan',
      name: 'Museum',
      type: ActivityType.activity,
      typeLabel: 'activity',
      location: 'City Museum',
    );
    final uri = activityMapIconUri(
      walk(placeId: ''),
      originStop: museum,
    );
    expect(uri!.queryParameters['travelmode'], 'walking');
    expect(uri.queryParameters['origin'], 'City Museum');
    expect(uri.queryParameters['origin_place_id'], isNull);
    expect(uri.queryParameters['destination'], 'Riverside Park');
    expect(uri.queryParameters['destination_place_id'], isNull);
  });

  test('a train arrival is the previous walking stop', () {
    final arrival = train();
    final stroll = walk();
    expect(
      priorWalkingDirectionsStop([arrival, stroll], stroll)?.id,
      'train-1',
    );
    expect(walkingOriginPlace(arrival)?.text, 'Union Station');
    expect(walkingOriginPlace(arrival)?.placeId, 'place-union');
  });

  test('no previous usable place keeps destination-only walking directions', () {
    final stroll = walk();
    expect(priorWalkingDirectionsStop([stroll], stroll), isNull);
    final uri = activityMapIconUri(stroll);
    expect(uri!.queryParameters['travelmode'], 'walking');
    expect(uri.queryParameters['origin'], isNull);
    expect(uri.queryParameters['destination'], 'Riverside Park');
  });

  test('Drive directions stay on driving when a prior stop is passed', () {
    final drive = Activity(
      id: 'drive-1',
      planId: 'plan',
      name: 'To the park',
      type: ActivityType.drive,
      typeLabel: 'drive',
      location: 'Riverside Park',
      googlePlaceId: 'place-park',
    );
    final uri = activityMapIconUri(drive);
    expect(uri!.queryParameters['travelmode'], 'driving');
    expect(uri.queryParameters['destination_place_id'], 'place-park');
    expect(uri.queryParameters['origin'], isNull);
  });

  test('Train directions stay on transit', () {
    final uri = activityMapIconUri(train());
    expect(uri!.queryParameters['travelmode'], 'transit');
    expect(uri.queryParameters['origin'], 'Penn Station');
    expect(uri.queryParameters['destination'], 'Union Station');
  });
}
