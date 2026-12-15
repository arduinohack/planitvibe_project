import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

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

  testWidgets('drive and train do not show boating time zones', (tester) async {
    addTearDown(tester.view.reset);
    await pumpForm(tester, 'drive');
    expect(find.text('Origin'), findsNothing);
    expect(find.text('Destination'), findsNothing);
    expect(find.text('Origin time zone'), findsNothing);
    expect(find.text('Destination time zone'), findsNothing);

    await pumpForm(tester, 'train_ferry');
    expect(find.text('Origin'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.text('Origin time zone'), findsNothing);
    expect(find.text('Destination time zone'), findsNothing);
  });
}
