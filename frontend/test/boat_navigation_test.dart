import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';
import 'package:planitvibe_frontend/utils/boat_navigation.dart';

void main() {
  const placeId = 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8';

  Activity boating({String place = placeId, String location = 'Harbor marina'}) {
    return Activity(
      planId: 'plan',
      name: 'Cross the bay',
      type: ActivityType.boating,
      typeLabel: 'boating',
      googlePlaceId: place,
      location: location,
    );
  }

  test('Boating directions open the preferred chart at the place id', () {
    final cmap = activityMapIconUri(boating());
    expect(cmap, isNotNull);
    expect(cmap!.host, 'appchart.c-map.com');
    expect(cmap.queryParameters['q'], placeId);

    final navionics = activityMapIconUri(
      boating(),
      boatNavigation: boatNavigationNavionics,
    );
    expect(navionics!.host, 'webapp.navionics.com');
    expect(navionics.queryParameters['q'], placeId);

    final google = activityMapIconUri(
      boating(),
      boatNavigation: boatNavigationGoogleMaps,
    );
    expect(google!.host, 'www.google.com');
    expect(google.path, '/maps/search/');
    expect(google.queryParameters['query_place_id'], placeId);
    expect(google.queryParameters['travelmode'], isNull);
  });

  test('Boating without a place id uses the Location text', () {
    final uri = activityMapIconUri(
      boating(place: '', location: 'Marina del Rey'),
      boatNavigation: boatNavigationNavionics,
    );
    expect(uri!.queryParameters['q'], 'Marina del Rey');
  });

  test('an unknown chart preference stays on C-MAP', () {
    final uri = activityMapIconUri(boating(), boatNavigation: 'waze');
    expect(uri!.host, 'appchart.c-map.com');
    expect(boatNavigationValue(null), boatNavigationCmap);
  });

  test('an Activity with a Place ID keeps Google driving directions', () {
    final activity = Activity(
      planId: 'plan',
      name: 'Museum visit',
      type: ActivityType.activity,
      typeLabel: 'activity',
      googlePlaceId: placeId,
      location: 'Louvre',
    );
    final uri = activityMapIconUri(activity);
    expect(uri!.host, 'www.google.com');
    expect(uri.path, '/maps/dir/');
    expect(uri.queryParameters['travelmode'], 'driving');
    expect(uri.queryParameters['destination_place_id'], placeId);
  });

  test('Walking/Cycling directions open Google Maps in walking mode', () {
    final withPlace = Activity(
      planId: 'plan',
      name: 'Riverside walk',
      type: ActivityType.walkingOrCycling,
      typeLabel: 'walking_or_cycling',
      googlePlaceId: placeId,
      location: 'Riverside Park',
    );
    final placed = activityMapIconUri(withPlace);
    expect(placed, isNotNull);
    expect(placed!.host, 'www.google.com');
    expect(placed.path, '/maps/dir/');
    expect(placed.queryParameters['travelmode'], 'walking');
    expect(placed.queryParameters['destination'], 'Riverside Park');
    expect(placed.queryParameters['destination_place_id'], placeId);

    final textOnly = activityMapIconUri(
      Activity(
        planId: 'plan',
        name: 'Riverside walk',
        type: ActivityType.walkingOrCycling,
        typeLabel: 'walking_or_cycling',
        location: 'Riverside Park',
      ),
    );
    expect(textOnly!.path, '/maps/dir/');
    expect(textOnly.queryParameters['travelmode'], 'walking');
    expect(textOnly.queryParameters['destination'], 'Riverside Park');
    expect(textOnly.queryParameters['destination_place_id'], isNull);

    expect(
      activityMapIconUri(
        Activity(
          planId: 'plan',
          name: 'Riverside walk',
          type: ActivityType.walkingOrCycling,
          typeLabel: 'walking_or_cycling',
        ),
      ),
      isNull,
    );
  });

  test('a Drive activity keeps Google driving directions', () {
    final drive = Activity(
      planId: 'plan',
      name: 'To the marina',
      type: ActivityType.drive,
      typeLabel: 'drive',
      googlePlaceId: placeId,
      location: 'Marina del Rey',
    );
    final uri = activityMapIconUri(
      drive,
      boatNavigation: boatNavigationNavionics,
    );
    expect(uri!.host, 'www.google.com');
    expect(uri.path, '/maps/dir/');
    expect(uri.queryParameters['travelmode'], 'driving');
    expect(uri.queryParameters['destination_place_id'], placeId);
  });

  test('Car Service keeps Google driving directions', () {
    final carService = Activity(
      planId: 'plan',
      name: 'Airport transfer',
      type: ActivityType.carService,
      typeLabel: 'car_service',
      googlePlaceId: placeId,
      location: 'JFK',
    );
    final uri = activityMapIconUri(carService);
    expect(uri!.path, '/maps/dir/');
    expect(uri.queryParameters['travelmode'], 'driving');
    expect(uri.queryParameters['destination_place_id'], placeId);
  });

  test('Ferry directions use transit and the two Place IDs', () {
    final ferry = Activity(
      planId: 'plan',
      name: 'Crossing',
      type: ActivityType.ferry,
      typeLabel: 'ferry',
      origin: 'Pier 52',
      destination: 'Island',
      originGooglePlaceId: 'place-pier',
      destinationGooglePlaceId: 'place-island',
      googlePlaceId: placeId,
    );
    final uri = activityMapIconUri(ferry, boatNavigation: boatNavigationNavionics);
    expect(uri, isNotNull);
    expect(uri!.host, 'www.google.com');
    expect(uri.path, '/maps/dir/');
    expect(uri.queryParameters['travelmode'], 'transit');
    expect(uri.queryParameters['origin_place_id'], 'place-pier');
    expect(uri.queryParameters['destination_place_id'], 'place-island');
    expect(uri.queryParameters['origin'], 'Pier 52');
    expect(uri.queryParameters['destination'], 'Island');
  });

  test('Ferry with only one end opens that place in Google Maps', () {
    final destinationOnly = activityMapIconUri(
      Activity(
        planId: 'plan',
        name: 'Crossing',
        type: ActivityType.ferry,
        typeLabel: 'ferry',
        destination: 'Island',
        destinationGooglePlaceId: 'place-island',
      ),
    );
    expect(destinationOnly!.path, '/maps/search/');
    expect(destinationOnly.queryParameters['query'], 'Island');
    expect(destinationOnly.queryParameters['query_place_id'], 'place-island');

    final originOnly = activityMapIconUri(
      Activity(
        planId: 'plan',
        name: 'Crossing',
        type: ActivityType.ferry,
        typeLabel: 'ferry',
        origin: 'Pier 52',
        originGooglePlaceId: 'place-pier',
      ),
    );
    expect(originOnly!.path, '/maps/search/');
    expect(originOnly.queryParameters['query'], 'Pier 52');
    expect(originOnly.queryParameters['query_place_id'], 'place-pier');
  });

  test('Ferry with no usable location has no Directions target', () {
    expect(
      activityMapIconUri(
        Activity(
          planId: 'plan',
          name: 'Crossing',
          type: ActivityType.ferry,
          typeLabel: 'ferry',
        ),
      ),
      isNull,
    );
  });

  test('Boating with no destination has no Directions target', () {
    expect(
      activityMapIconUri(boating(place: '  ', location: '  ')),
      isNull,
    );
  });

  Activity trainFerry({
    String origin = 'Penn Station',
    String destination = 'Union Station',
    String originPlaceId = 'place-penn',
    String destinationPlaceId = 'place-union',
  }) {
    return Activity(
      planId: 'plan',
      name: 'Northeast Regional',
      type: ActivityType.train,
      typeLabel: 'train',
      origin: origin,
      destination: destination,
      originGooglePlaceId: originPlaceId,
      destinationGooglePlaceId: destinationPlaceId,
    );
  }

  test('Train with both endpoints opens Google Maps transit directions', () {
    final uri = activityMapIconUri(trainFerry());
    expect(uri, isNotNull);
    expect(uri!.host, 'www.google.com');
    expect(uri.path, '/maps/dir/');
    expect(uri.queryParameters['travelmode'], 'transit');
    expect(uri.queryParameters['origin'], 'Penn Station');
    expect(uri.queryParameters['destination'], 'Union Station');
    expect(uri.queryParameters['origin_place_id'], 'place-penn');
    expect(uri.queryParameters['destination_place_id'], 'place-union');
  });

  test('Train directions still work from origin and destination text', () {
    final uri = activityMapIconUri(
      trainFerry(originPlaceId: '', destinationPlaceId: ''),
    );
    expect(uri!.path, '/maps/dir/');
    expect(uri.queryParameters['origin'], 'Penn Station');
    expect(uri.queryParameters['destination'], 'Union Station');
    expect(uri.queryParameters['origin_place_id'], isNull);
    expect(uri.queryParameters['destination_place_id'], isNull);
  });

  test('Train with only a destination opens that place in Google Maps', () {
    final uri = activityMapIconUri(
      trainFerry(origin: '', originPlaceId: ''),
    );
    expect(uri!.host, 'www.google.com');
    expect(uri.path, '/maps/search/');
    expect(uri.queryParameters['query'], 'Union Station');
    expect(uri.queryParameters['query_place_id'], 'place-union');
    expect(uri.queryParameters['travelmode'], isNull);
  });

  test('Train with only an origin opens that place in Google Maps', () {
    final uri = activityMapIconUri(
      trainFerry(destination: '  ', destinationPlaceId: ''),
    );
    expect(uri!.path, '/maps/search/');
    expect(uri.queryParameters['query'], 'Penn Station');
    expect(uri.queryParameters['query_place_id'], 'place-penn');
  });

  test('Train with no usable location has no Directions target', () {
    expect(
      activityMapIconUri(
        trainFerry(
          origin: '  ',
          destination: '',
          originPlaceId: '',
          destinationPlaceId: '  ',
        ),
      ),
      isNull,
    );
  });

  test('a stored train_ferry row still opens Train directions', () {
    final uri = activityMapIconUri(
      Activity(
        planId: 'plan',
        name: 'Northeast Regional',
        type: ActivityType.train,
        typeLabel: 'train_ferry',
        origin: 'Penn Station',
        destination: 'Union Station',
        originGooglePlaceId: 'place-penn',
        destinationGooglePlaceId: 'place-union',
      ),
    );
    expect(uri!.path, '/maps/dir/');
    expect(uri.queryParameters['travelmode'], 'transit');
  });
}
