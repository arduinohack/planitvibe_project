import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';
import 'package:provider/provider.dart';

void main() {
  Activity sample(String type) {
    return Activity(
      planId: 'plan-1',
      name: 'Harbor run',
      type: ActivityType.boating,
      typeLabel: type,
      location: 'Marina',
      origin: 'Miami',
      destination: 'Nassau',
      startTimeZone: 'America/New_York',
      endTimeZone: 'Europe/Paris',
      originTimeZone: 'America/New_York',
      destinationTimeZone: 'Europe/Paris',
    );
  }

  Future<void> pumpForm(WidgetTester tester, String type) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          key: ValueKey(type),
          title: 'Edit activity',
          actionLabel: 'Save',
          activity: sample(type),
          planTimeZone: 'UTC',
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('boating shows origin and destination after location', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpForm(tester, 'boating');

    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Origin time zone'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.text('Destination time zone'), findsOneWidget);

    final location = tester.getTopLeft(find.text('Location')).dy;
    final origin = tester.getTopLeft(find.text('Origin')).dy;
    final originZone = tester.getTopLeft(find.text('Origin time zone')).dy;
    final destination = tester.getTopLeft(find.text('Destination')).dy;
    final destinationZone =
        tester.getTopLeft(find.text('Destination time zone')).dy;
    expect(location, lessThan(origin));
    expect(origin, lessThan(originZone));
    expect(originZone, lessThan(destination));
    expect(destination, lessThan(destinationZone));
  });

  testWidgets('train ferry shows the same origin pair without flight pieces', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpForm(tester, 'train_ferry');

    expect(find.text('Location'), findsNothing);
    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Origin time zone'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.text('Destination time zone'), findsOneWidget);
    expect(find.text('Flight number'), findsNothing);
    expect(find.text('Departing code'), findsNothing);
    expect(find.text('Airport Code'), findsNothing);
    expect(find.text('Add leg'), findsNothing);

    final origin = tester.getTopLeft(find.text('Origin')).dy;
    final originZone = tester.getTopLeft(find.text('Origin time zone')).dy;
    final destination = tester.getTopLeft(find.text('Destination')).dy;
    final destinationZone =
        tester.getTopLeft(find.text('Destination time zone')).dy;
    expect(origin, lessThan(originZone));
    expect(originZone, lessThan(destination));
    expect(destination, lessThan(destinationZone));
    expect(find.text('Miami'), findsOneWidget);
    expect(find.text('Nassau'), findsOneWidget);
  });

  testWidgets('other types do not gain the origin pair', (tester) async {
    addTearDown(tester.view.reset);
    for (final type in ['drive', 'public_transport', 'walking_or_cycling']) {
      await pumpForm(tester, type);
      expect(find.text('Origin'), findsNothing);
      expect(find.text('Destination'), findsNothing);
      expect(find.text('Origin time zone'), findsNothing);
      expect(find.text('Destination time zone'), findsNothing);
    }

    await pumpForm(tester, 'shuttle');
    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.text('Origin time zone'), findsNothing);
    expect(find.text('Destination time zone'), findsNothing);
    expect(find.text('Origin country'), findsOneWidget);
  });

  testWidgets('grouping labels are hidden and name stays above start', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    for (final type in ['drive', 'train_ferry', 'boating']) {
      await pumpForm(tester, type);
      for (final label in [
        'Identity',
        'Timing',
        'Place',
        'Logistics',
        'Links',
        'Notes',
        'Other',
      ]) {
        expect(find.text(label), findsNothing);
      }
      final name = tester.getTopLeft(find.text('Name')).dy;
      final start = tester.getTopLeft(find.text('Start')).dy;
      expect(name, lessThan(start));
    }
  });

  testWidgets('flight train and boating keep the pair and drive clears it', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => UserProvider()),
          ChangeNotifierProvider(create: (_) => PlanProvider()),
        ],
        child: MaterialApp(
          home: ActivityFormDialog(
            title: 'Edit activity',
            actionLabel: 'Save',
            planTimeZone: 'UTC',
            activity: Activity(
              planId: 'plan-1',
              name: 'AA 100',
              type: ActivityType.flight,
              typeLabel: 'flight',
              legs: const [
                FlightLeg(
                  origin: 'New York',
                  originCode: 'JFK',
                  originTimeZone: 'America/New_York',
                  destination: 'Chicago',
                  destinationCode: 'ORD',
                  destinationTimeZone: 'America/Chicago',
                  flightNumber: 'DL100',
                ),
                FlightLeg(
                  origin: 'Chicago',
                  originCode: 'ORD',
                  originTimeZone: 'America/Chicago',
                  destination: 'London',
                  destinationCode: 'LHR',
                  destinationTimeZone: 'Europe/London',
                  flightNumber: 'DL200',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Flight number'), findsWidgets);
    expect(find.text('Add leg'), findsOneWidget);
    expect(find.text('New York'), findsOneWidget);
    expect(find.text('London'), findsOneWidget);

    await chooseActivityType(tester, 'Train/Ferry');
    expect(find.text('New York'), findsOneWidget);
    expect(find.text('London'), findsOneWidget);
    expect(find.text('Chicago'), findsNothing);
    expect(find.text('Origin time zone'), findsOneWidget);
    expect(find.text('Destination time zone'), findsOneWidget);
    expect(find.text('Flight number'), findsNothing);
    expect(find.text('Departing code'), findsNothing);
    expect(find.text('Airport Code'), findsNothing);
    expect(find.text('Add leg'), findsNothing);
    expect(find.byTooltip('America/New_York'), findsWidgets);
    expect(find.byTooltip('Europe/London'), findsWidgets);

    await chooseActivityType(tester, 'Boating');
    expect(find.text('New York'), findsOneWidget);
    expect(find.text('London'), findsOneWidget);
    expect(find.text('Origin time zone'), findsOneWidget);
    expect(find.text('Flight number'), findsNothing);
    expect(find.text('Add leg'), findsNothing);

    await chooseActivityType(tester, 'Flight');
    expect(find.text('New York'), findsOneWidget);
    expect(find.text('London'), findsOneWidget);
    expect(find.text('Chicago'), findsNothing);
    expect(find.text('Flight number'), findsOneWidget);
    expect(find.text('Airport Code'), findsNWidgets(2));
    expect(find.text('Departing'), findsNothing);
    expect(find.text('Service provider'), findsNothing);
    expect(find.text('Search Places'), findsNothing);
    expect(find.text('Selected place'), findsNothing);
    expect(find.text('Add leg'), findsOneWidget);
    expect(find.text('DL100'), findsOneWidget);
    expect(find.text('Origin time zone'), findsNothing);

    await chooseActivityType(tester, 'Drive');
    expect(find.text('Origin'), findsNothing);
    expect(find.text('Destination'), findsNothing);
    expect(find.text('Origin time zone'), findsNothing);
    expect(find.text('New York'), findsNothing);
    expect(find.text('London'), findsNothing);
    expect(find.text('Flight number'), findsNothing);

    await chooseActivityType(tester, 'Train/Ferry');
    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.text('Origin time zone'), findsOneWidget);
    expect(find.text('New York'), findsNothing);
    expect(find.text('London'), findsNothing);
  });
}

Future<void> chooseActivityType(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const ValueKey('activity-type-title')));
  await tester.pumpAndSettle();
  final tile = find.widgetWithText(ListTile, label);
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
  await tester.pumpAndSettle();
}
