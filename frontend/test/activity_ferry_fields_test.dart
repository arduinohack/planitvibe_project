import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';
import 'package:provider/provider.dart';

void main() {
  Future<void> pickFerry(WidgetTester tester) async {
    await tester.pump();
    await tester.pumpAndSettle();
    final tile = find.widgetWithText(ListTile, 'Ferry');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();
  }

  testWidgets('a new ferry starts at duration 0 with Search Places', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Add',
          planTimeZone: 'UTC',
          initialStart: DateTime.utc(2026, 6, 1, 12),
          initialEnd: DateTime.utc(2026, 6, 1, 15),
          priorDestinationPlaceId: 'place-pier',
          priorDestinationName: 'Pier 52',
        ),
      ),
    );
    await pickFerry(tester);

    final start = tester
        .widget<Text>(find.byKey(const ValueKey('activity-start-zone-clock')))
        .data;
    final end = tester
        .widget<Text>(find.byKey(const ValueKey('activity-end-zone-clock')))
        .data;
    expect(start, '06/01  12:00');
    expect(end, start);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration-hours')))
          .controller
          ?.text,
      '0',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration-minutes')))
          .controller
          ?.text,
      '0',
    );
    expect(find.text('Origin Location'), findsOneWidget);
    expect(find.text('Destination Location'), findsOneWidget);
    expect(find.byKey(const ValueKey('origin-search-places')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('destination-search-places')),
      findsOneWidget,
    );
    expect(find.text('Service provider'), findsNothing);
    expect(find.text('Room number'), findsNothing);
    expect(find.text('Add leg'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('boating-origin-location')))
          .controller
          ?.text,
      'Pier 52',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('boating-origin-location')))
          .style
          ?.fontStyle,
      FontStyle.italic,
    );
    expect(find.byKey(const ValueKey('boating-origin-matched')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('boating-destination-location')),
          )
          .controller
          ?.text,
      '',
    );
  });

  testWidgets('a new ferry leaves the origin empty without a prior Place ID', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Add',
          planTimeZone: 'UTC',
          initialStart: DateTime.utc(2026, 6, 1, 12),
        ),
      ),
    );
    await pickFerry(tester);

    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('boating-origin-location')))
          .controller
          ?.text,
      '',
    );
    expect(
      find.byKey(const ValueKey('boating-origin-unmatched')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('boating-origin-location')))
          .style
          ?.fontStyle,
      isNot(FontStyle.italic),
    );
  });

  testWidgets('a read-only ferry stays italic and hides Search Places', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Activity',
          actionLabel: 'Save',
          readOnly: true,
          planTimeZone: 'UTC',
          activity: Activity(
            planId: 'plan-1',
            name: 'Crossing',
            type: ActivityType.ferry,
            typeLabel: 'ferry',
            origin: 'Pier 52',
            destination: 'Island',
            originGooglePlaceId: 'place-pier',
            destinationGooglePlaceId: 'place-island',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Activity'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('boating-origin-location')),
          )
          .style
          ?.fontStyle,
      FontStyle.italic,
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('boating-destination-location')),
          )
          .style
          ?.fontStyle,
      FontStyle.italic,
    );
    expect(find.byKey(const ValueKey('origin-search-places')), findsNothing);
    expect(
      find.byKey(const ValueKey('destination-search-places')),
      findsNothing,
    );
  });

  testWidgets('changing to ferry keeps Place IDs and drive clears them', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 2400);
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
              name: 'Crossing',
              type: ActivityType.boating,
              typeLabel: 'boating',
              origin: 'Pier 52',
              destination: 'Island',
              originGooglePlaceId: 'place-pier',
              destinationGooglePlaceId: 'place-island',
              startTime: DateTime.utc(2026, 6, 1, 12),
              endTime: DateTime.utc(2026, 6, 1, 14),
              duration: const Duration(hours: 2),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final ferry = find.widgetWithText(ListTile, 'Ferry');
    await tester.ensureVisible(ferry);
    await tester.tap(ferry);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('boating-origin-location')),
          )
          .style
          ?.fontStyle,
      FontStyle.italic,
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('boating-destination-location')),
          )
          .style
          ?.fontStyle,
      FontStyle.italic,
    );

    await tester.enterText(
      find.byKey(const ValueKey('boating-destination-location')),
      'Island dock',
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('boating-destination-location')),
          )
          .style
          ?.fontStyle,
      isNot(FontStyle.italic),
    );
    expect(
      find.byKey(const ValueKey('boating-destination-unmatched')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('boating-origin-location')))
          .style
          ?.fontStyle,
      FontStyle.italic,
    );

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final drive = find.widgetWithText(ListTile, 'Drive');
    await tester.ensureVisible(drive);
    await tester.tap(drive);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('Origin Location'), findsNothing);
    expect(find.text('Destination Location'), findsNothing);
    expect(find.text('Pier 52'), findsNothing);
    expect(find.text('Island dock'), findsNothing);
  });
}
