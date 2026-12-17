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

    final same = activityMapIconUri(
      Activity(
        planId: 'plan',
        name: 'Crossing',
        type: ActivityType.ferry,
        typeLabel: 'ferry',
        originGooglePlaceId: 'place-pier',
        destinationGooglePlaceId: 'place-pier',
      ),
    );
    expect(same, isNull);
  });

  test('Boating with no destination has no Directions target', () {
    expect(
      activityMapIconUri(boating(place: '  ', location: '  ')),
      isNull,
    );
  });
}
