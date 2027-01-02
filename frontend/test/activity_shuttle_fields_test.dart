import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  Activity shuttle({
    String origin = 'Hotel lobby',
    String destination = 'Airport',
    String originPlaceId = '',
    String destinationPlaceId = '',
  }) {
    return Activity(
      planId: 'plan-1',
      name: 'Airport shuttle',
      type: ActivityType.shuttle,
      typeLabel: 'shuttle',
      origin: origin,
      originCountry: 'US',
      destination: destination,
      originGooglePlaceId: originPlaceId,
      destinationGooglePlaceId: destinationPlaceId,
      startTimeZone: 'America/New_York',
      endTimeZone: 'America/New_York',
    );
  }

  Future<void> pumpShuttle(
    WidgetTester tester, {
    required Activity activity,
    bool readOnly = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: readOnly ? 'Activity' : 'Edit activity',
          actionLabel: 'Save',
          readOnly: readOnly,
          planTimeZone: 'UTC',
          activity: activity,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('shuttle origin and destination open Find Name', (tester) async {
    addTearDown(tester.view.reset);
    await pumpShuttle(tester, activity: shuttle());

    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.text('Origin country'), findsOneWidget);
    expect(find.byKey(const ValueKey('origin-find-place')), findsOneWidget);
    expect(find.byKey(const ValueKey('destination-find-place')), findsOneWidget);
    expect(find.text('Find\nName'), findsNWidgets(2));
    expect(find.text('Hotel lobby'), findsOneWidget);
    expect(find.text('Airport'), findsOneWidget);
    expect(find.text('Origin time zone'), findsNothing);
    expect(find.byKey(const ValueKey('origin-clear-place')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-clear-place')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('origin-find-place')));
    await tester.pump();
    expect(find.text('Search Places'), findsOneWidget);
    Navigator.of(tester.element(find.text('Search Places'))).pop();
    await tester.pump();
  });

  testWidgets('a matched shuttle place shows Change Name and Clear removes it', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpShuttle(
      tester,
      activity: shuttle(
        originPlaceId: 'place-hotel',
        destinationPlaceId: 'place-airport',
      ),
    );

    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('shuttle-origin-location')),
          )
          .style
          ?.fontStyle,
      FontStyle.italic,
    );
    expect(find.byKey(const ValueKey('origin-change-place')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-change-place')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('origin-clear-place')));
    await tester.pump();

    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('shuttle-origin-location')),
          )
          .controller
          ?.text,
      '',
    );
    expect(find.text('Hotel lobby'), findsNothing);
    expect(find.text('Airport'), findsOneWidget);
    expect(find.byKey(const ValueKey('origin-find-place')), findsOneWidget);
    expect(find.byKey(const ValueKey('origin-clear-place')), findsNothing);
  });

  testWidgets('a read-only shuttle shows the names and hides place controls', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpShuttle(
      tester,
      readOnly: true,
      activity: shuttle(
        originPlaceId: 'place-hotel',
        destinationPlaceId: 'place-airport',
      ),
    );

    expect(find.text('Hotel lobby'), findsOneWidget);
    expect(find.text('Airport'), findsOneWidget);
    expect(find.text('Find\nName'), findsNothing);
    expect(find.text('Change\nName'), findsNothing);
    expect(find.text('Clear'), findsNothing);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('shuttle-origin-location')),
          )
          .enabled,
      isFalse,
    );
  });

  testWidgets('cruise keeps plain origin and destination fields', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          activity: Activity(
            planId: 'plan-1',
            name: 'Island cruise',
            type: ActivityType.cruise,
            typeLabel: 'cruise',
            origin: 'Miami',
            destination: 'Nassau',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.byKey(const ValueKey('origin-find-place')), findsNothing);
    expect(find.text('Find\nName'), findsNothing);
  });

  test('shuttle directions use driving and the endpoint Place IDs', () {
    final uri = activityMapIconUri(
      shuttle(
        originPlaceId: 'place-hotel',
        destinationPlaceId: 'place-airport',
      ),
    );
    expect(uri, isNotNull);
    expect(uri!.path, '/maps/dir/');
    expect(uri.queryParameters['travelmode'], 'driving');
    expect(uri.queryParameters['origin'], 'Hotel lobby');
    expect(uri.queryParameters['destination'], 'Airport');
    expect(uri.queryParameters['origin_place_id'], 'place-hotel');
    expect(uri.queryParameters['destination_place_id'], 'place-airport');
  });

  test('text-only shuttle ends still open driving directions', () {
    final uri = activityMapIconUri(shuttle());
    expect(uri!.queryParameters['travelmode'], 'driving');
    expect(uri.queryParameters['origin'], 'Hotel lobby');
    expect(uri.queryParameters['destination'], 'Airport');
    expect(uri.queryParameters['origin_place_id'], isNull);
    expect(uri.queryParameters['destination_place_id'], isNull);
  });

  test('train directions stay on transit', () {
    final uri = activityMapIconUri(
      Activity(
        planId: 'plan-1',
        name: 'Northeast Regional',
        type: ActivityType.train,
        typeLabel: 'train',
        origin: 'Penn Station',
        destination: 'Union Station',
        originGooglePlaceId: 'place-penn',
        destinationGooglePlaceId: 'place-union',
      ),
    );
    expect(uri!.queryParameters['travelmode'], 'transit');
  });
}
