import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  Activity train({
    String origin = 'Penn Station',
    String destination = 'Union Station',
    String originPlaceId = '',
    String destinationPlaceId = '',
  }) {
    return Activity(
      planId: 'plan-1',
      name: 'Northeast Regional',
      type: ActivityType.train,
      typeLabel: 'train',
      origin: origin,
      destination: destination,
      originGooglePlaceId: originPlaceId,
      destinationGooglePlaceId: destinationPlaceId,
      originTimeZone: 'America/New_York',
      destinationTimeZone: 'America/New_York',
      startTimeZone: 'America/New_York',
      endTimeZone: 'America/New_York',
    );
  }

  Future<void> pumpTrain(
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

  testWidgets('train origin and destination open Find Name', (tester) async {
    addTearDown(tester.view.reset);
    await pumpTrain(tester, activity: train());

    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.byKey(const ValueKey('origin-find-place')), findsOneWidget);
    expect(find.byKey(const ValueKey('destination-find-place')), findsOneWidget);
    expect(find.text('Find\nName'), findsNWidgets(2));
    expect(find.text('Penn Station'), findsOneWidget);
    expect(find.text('Union Station'), findsOneWidget);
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

  testWidgets('a matched train place shows Change Name and Clear removes it', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpTrain(
      tester,
      activity: train(
        originPlaceId: 'place-penn',
        destinationPlaceId: 'place-union',
      ),
    );

    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('train-origin-location')),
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
    expect(find.text('Change\nName'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('origin-clear-place')));
    await tester.pump();

    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('train-origin-location')),
          )
          .controller
          ?.text,
      '',
    );
    expect(find.text('Penn Station'), findsNothing);
    expect(find.text('Union Station'), findsOneWidget);
    expect(find.byKey(const ValueKey('origin-find-place')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-change-place')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('origin-clear-place')), findsNothing);
  });

  testWidgets('a read-only train shows the names and hides place controls', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpTrain(
      tester,
      readOnly: true,
      activity: train(
        originPlaceId: 'place-penn',
        destinationPlaceId: 'place-union',
      ),
    );

    expect(find.text('Penn Station'), findsOneWidget);
    expect(find.text('Union Station'), findsOneWidget);
    expect(find.text('Find\nName'), findsNothing);
    expect(find.text('Change\nName'), findsNothing);
    expect(find.text('Clear'), findsNothing);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('train-origin-location')),
          )
          .enabled,
      isFalse,
    );
  });

  testWidgets('boating and ferry keep Search Places', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 2400);
    for (final type in ['boating', 'ferry']) {
      await tester.pumpWidget(
        MaterialApp(
          home: ActivityFormDialog(
            key: ValueKey(type),
            title: 'Edit activity',
            actionLabel: 'Save',
            planTimeZone: 'UTC',
            activity: Activity(
              planId: 'plan-1',
              name: 'Crossing',
              type: ActivityType.boating,
              typeLabel: type,
              origin: 'Pier 52',
              destination: 'Island',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('origin-search-places')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('destination-search-places')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('origin-find-place')), findsNothing);
      expect(find.text('Find\nName'), findsNothing);
    }
  });
}
