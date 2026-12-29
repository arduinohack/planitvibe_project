import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/models/airline.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';
import 'package:planitvibe_frontend/utils/airline_catalog.dart';
import 'package:provider/provider.dart';

void main() {
  Future<void> openCreate(
    WidgetTester tester, {
    DateTime? initialStart,
    DateTime? initialEnd,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () {
                  Navigator.of(context).push<Object?>(
                    MaterialPageRoute(
                      builder: (context) => ActivityFormDialog(
                        title: 'Edit Activity',
                        actionLabel: 'Add',
                        planTimeZone: 'UTC',
                        initialStart: initialStart,
                        initialEnd: initialEnd,
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Activity timed(String type, {List<FlightLeg> legs = const []}) {
    return Activity(
      planId: 'plan-1',
      name: 'Crossing',
      type: type == 'flight' ? ActivityType.flight : ActivityType.train,
      typeLabel: type,
      startTime: DateTime.utc(2026, 6, 1, 10),
      endTime: DateTime.utc(2026, 6, 1, 12),
      startTimeZone: 'UTC',
      endTimeZone: 'UTC',
      legs: legs,
    );
  }

  Future<void> pumpEdit(WidgetTester tester, Activity activity) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          activity: activity,
          linkTitleFetcher: (url) async => 'Fetched title',
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('create opens on the type picker and cancel creates nothing', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    Object? popped = 'pending';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () async {
                  popped = await Navigator.of(context).push<Object?>(
                    MaterialPageRoute(
                      builder: (context) => const ActivityFormDialog(
                        title: 'Edit Activity',
                        actionLabel: 'Add',
                        planTimeZone: 'UTC',
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('New'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-type-search')), findsNothing);
    expect(find.text('Activity type'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Flight'), findsOneWidget);
    expect(find.text('Name'), findsNothing);
    expect(find.text('Save the activity to attach a file.'), findsNothing);
    expect(
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.save)).onPressed,
      isNull,
    );
    expect(find.byTooltip('Delete activity'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('activity-type-cancel')));
    await tester.pumpAndSettle();
    expect(popped, isNull);
    expect(find.text('Open'), findsOneWidget);
  });

  test('type-ahead prefix resets after one second', () {
    final start = DateTime.utc(2026, 6, 1, 12);
    expect(
      activityTypeAheadPrefix(
        previous: '',
        lastTyped: null,
        now: start,
        character: 'b',
      ),
      'b',
    );
    expect(
      activityTypeAheadPrefix(
        previous: 'b',
        lastTyped: start,
        now: start.add(const Duration(milliseconds: 1000)),
        character: 'o',
      ),
      'bo',
    );
    expect(
      activityTypeAheadPrefix(
        previous: 'bo',
        lastTyped: start,
        now: start.add(const Duration(milliseconds: 1001)),
        character: 'd',
      ),
      'd',
    );
  });

  testWidgets('a chosen type shows a dense form without group labels', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    var now = DateTime.utc(2026, 6, 1, 12);
    activityTypeDialogClock = () => now;
    addTearDown(() {
      activityTypeDialogClock = DateTime.now;
    });
    await openCreate(
      tester,
      initialStart: DateTime.utc(2026, 6, 1, 8),
      initialEnd: DateTime.utc(2026, 6, 1, 9),
    );

    await typePrefix(tester, 'bo');
    expect(find.widgetWithText(ListTile, 'Boating'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Flight'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Dining'), findsNothing);
    expect(find.text('No matching types'), findsNothing);

    now = now.add(const Duration(milliseconds: 1100));
    await typePrefix(tester, 'zzz');
    expect(find.text('No matching types'), findsOneWidget);
    expect(
      tester.widget<TextButton>(find.byKey(const ValueKey('activity-type-ok'))).onPressed,
      isNull,
    );

    now = now.add(const Duration(milliseconds: 1100));
    await typePrefix(tester, 'di');
    expect(find.widgetWithText(ListTile, 'Dining'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Drive'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Flight'), findsNothing);

    await tester.tap(find.widgetWithText(ListTile, 'Dining'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('New (Dining)'), findsOneWidget);
    expect(find.text('Find\nName'), findsOneWidget);
    expect(find.text('Change\nName'), findsNothing);
    expect(find.text('Name'), findsWidgets);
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

    final nameField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'Name',
    );
    expect(tester.getSize(nameField).width, greaterThan(250));
    final name = tester.getTopLeft(find.text('Name').first).dy;
    final detailsTop = tester.getTopLeft(find.text('Details/Notes')).dy;
    final start = tester.getTopLeft(find.text('Start')).dy;
    final end = tester.getTopLeft(find.text('End')).dy;
    final duration = tester.getTopLeft(find.text('Duration')).dy;
    expect(name, lessThan(detailsTop));
    expect(detailsTop, lessThan(start));
    expect(name, lessThan(start));
    expect((start - end).abs(), lessThan(2));
    expect((start - duration).abs(), lessThan(2));
    expect(tester.getTopLeft(find.text('End')).dx, greaterThan(tester.getTopLeft(find.text('Start')).dx));
    expect(
      (tester.getTopLeft(find.byKey(const ValueKey('activity-start-zone-clock'))).dy -
              tester.getTopLeft(find.byKey(const ValueKey('activity-start-zone|UTC'))).dy)
          .abs(),
      lessThan(20),
    );
    expect(
      (tester.getTopLeft(find.byKey(const ValueKey('activity-end-zone-clock'))).dy -
              tester.getTopLeft(find.byKey(const ValueKey('activity-end-zone|UTC'))).dy)
          .abs(),
      lessThan(20),
    );
    expect(
      tester.getTopLeft(find.text('Duration')).dx,
      greaterThan(tester.getTopLeft(find.text('End')).dx),
    );

    expect(find.byTooltip('Clear'), findsNWidgets(2));
    expect(find.byIcon(Icons.close), findsNWidgets(2));
    expect(find.text('Clear'), findsNothing);
    final durationHours = tester.widget<TextField>(
      find.byKey(const ValueKey('duration-hours')),
    );
    final durationMinutes = tester.widget<TextField>(
      find.byKey(const ValueKey('duration-minutes')),
    );
    expect(durationHours.style?.fontSize, 14);
    expect(durationMinutes.style?.fontSize, 14);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('activity-start-zone-clock'))).style?.fontSize,
      durationHours.style?.fontSize,
    );
    expect(tester.getSize(find.byKey(const ValueKey('duration-hours'))).width, 48);
    expect(tester.getSize(find.byKey(const ValueKey('duration-minutes'))).width, 72);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('duration-hours')),
        matching: find.byType(InputDecorator),
      ),
      findsOneWidget,
    );

    final details = tester.widget<TextField>(
      find.byKey(const ValueKey('activity-details')),
    );
    expect(find.text('Details/Notes'), findsOneWidget);
    expect(details.minLines, 1);
    expect(details.maxLines, 4);
    expect(details.style?.fontSize, 13);

    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.save))
          .onPressed,
      isNotNull,
    );
    expect(find.text('Save the activity to attach a file.'), findsOneWidget);
    expect(find.byKey(const ValueKey('override-activity-times')), findsNothing);
    expect(find.text('Baggage claim'), findsNothing);
    expect(find.text('Search Places'), findsNothing);
    expect(find.text('Selected place'), findsNothing);
    expect(find.text('Service provider'), findsNothing);
    expect(find.text('URL Links'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('url-links-group')),
        matching: find.text('Add link'),
      ),
      findsOneWidget,
    );
    final costTop = tester.getTopLeft(find.text('Cost')).dy;
    final estimatedTop = tester.getTopLeft(find.text('Estimated')).dy;
    expect((costTop - estimatedTop).abs(), lessThan(48));
    expect(find.byType(SegmentedButton<String>), findsOneWidget);
  });

  testWidgets('train times lock start end and duration until override', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpEdit(tester, timed('train'));

    expect(find.byKey(const ValueKey('duration-display')), findsOneWidget);
    final lockedDuration = tester.widget<Text>(find.byKey(const ValueKey('duration-display')));
    expect(lockedDuration.data, '2:00');
    expect(lockedDuration.style?.fontSize, 14);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('duration-display')),
        matching: find.byType(InputDecorator),
      ),
      findsNothing,
    );
    expect(find.text('2:00'), findsOneWidget);
    expect(
      tester.widget<DropdownButton<String>>(
        find.byKey(const ValueKey('activity-start-zone|UTC')),
      ).onChanged,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('override-activity-times')));
    await tester.pump();

    final hours = tester.widget<TextField>(
      find.byKey(const ValueKey('duration-hours')),
    );
    expect(hours.enabled, isTrue);
    expect(hours.style?.fontSize, 14);
    expect(
      tester.widget<DropdownButton<String>>(
        find.byKey(const ValueKey('activity-start-zone|UTC')),
      ).onChanged,
      isNotNull,
    );
  });

  testWidgets('flight legs lock the span and override restores leg one', (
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
            title: 'Edit Activity',
            actionLabel: 'Save',
            planTimeZone: 'UTC',
            activity: Activity(
              planId: 'plan-1',
              name: 'AA 100',
              type: ActivityType.flight,
              typeLabel: 'flight',
              legs: [
                FlightLeg(
                  origin: 'New York',
                  destination: 'Chicago',
                  originTimeZone: 'UTC',
                  destinationTimeZone: 'UTC',
                  departure: DateTime.utc(2026, 6, 1, 15),
                  arrival: DateTime.utc(2026, 6, 1, 16),
                ),
                FlightLeg(
                  origin: 'Chicago',
                  destination: 'London',
                  originTimeZone: 'UTC',
                  destinationTimeZone: 'UTC',
                  departure: DateTime.utc(2026, 6, 1, 12),
                  arrival: DateTime.utc(2026, 6, 1, 20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('activity-start-zone-clock'))).data,
      '06/01  12:00',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('activity-end-zone-clock'))).data,
      '06/01  20:00',
    );
    expect(find.text('8:00'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('duration-display'))).style?.fontSize,
      14,
    );

    await tester.tap(find.byKey(const ValueKey('override-activity-times')));
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('activity-start-zone-clock'))).data,
      '06/01  15:00',
    );
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('duration-hours'))).enabled,
      isTrue,
    );
  });

  testWidgets('add link fetches a title and existing links are delete-only', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpEdit(
      tester,
      Activity(
        planId: 'plan-1',
        name: 'Drive',
        type: ActivityType.drive,
        typeLabel: 'drive',
        urlLinks: [
          UrlLink(linkUrl: 'https://example.com/old', linkTitle: 'Old page'),
        ],
      ),
    );

    expect(find.text('URL Links'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('url-links-group')),
        matching: find.text('Old page'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('url-links-group')),
        matching: find.text('Add link'),
      ),
      findsOneWidget,
    );
    expect(find.text('Old page'), findsOneWidget);
    expect(find.text('https://example.com/old'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.labelText == 'URL',
      ),
      findsNothing,
    );

    await tester.tap(find.byTooltip('Remove link'));
    await tester.pump();
    expect(find.text('Old page'), findsNothing);

    await tester.tap(find.text('Add link'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('add-link-url')),
      'https://example.com/a',
    );
    await tester.tap(find.text('Look up title'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('add-link-title'))).controller?.text,
      'Fetched title',
    );
    await tester.enterText(
      find.byKey(const ValueKey('add-link-title')),
      'My chart',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('My chart'), findsOneWidget);
    expect(find.text('Fetched title'), findsNothing);
    expect(find.text('https://example.com/a'), findsNothing);
    expect(find.byTooltip('Remove link'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.labelText == 'URL',
      ),
      findsNothing,
    );
  });

  testWidgets('location uses Find Name and italic only for a Places match', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          activity: Activity(
            planId: 'plan-1',
            name: 'Lunch',
            type: ActivityType.dining,
            typeLabel: 'dining',
            location: 'Cafe Paris',
            googlePlaceId: 'place-cafe',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final location = find.byKey(const ValueKey('activity-location'));
    final name = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'Name',
    );
    expect(tester.widget<TextField>(location).style?.fontStyle, FontStyle.italic);
    expect(tester.getSize(location).width, lessThan(tester.getSize(name).width));
    expect(find.text('Find\nName'), findsNothing);
    final change = find.byKey(const ValueKey('location-change-place'));
    expect(find.text('Change\nName'), findsOneWidget);
    final locationBox = tester.getRect(location);
    final changeBox = tester.getRect(change);
    expect(changeBox.left, greaterThan(locationBox.right - 1));
    expect(changeBox.left, lessThan(locationBox.right + 8));

    await tester.enterText(location, 'Cafe Paris edited');
    await tester.pump();

    expect(tester.widget<TextField>(location).style?.fontStyle, isNot(FontStyle.italic));
    expect(find.text('Change\nName'), findsOneWidget);
    expect(find.text('Find\nName'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('location-change-place')));
    await tester.pump();
    expect(find.text('Search Places'), findsOneWidget);
    Navigator.of(tester.element(find.text('Search Places'))).pop();
    await tester.pump();
  });

  testWidgets('a read-only location stays italic and hides the place button', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          readOnly: true,
          activity: Activity(
            planId: 'plan-1',
            name: 'Lunch',
            type: ActivityType.dining,
            typeLabel: 'dining',
            location: 'Cafe Paris',
            googlePlaceId: 'place-cafe',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('activity-location'))).style?.fontStyle,
      FontStyle.italic,
    );
    expect(find.text('Find\nName'), findsNothing);
    expect(find.text('Change\nName'), findsNothing);
    expect(find.text('Search Places'), findsNothing);
  });

  testWidgets('a clean form leaves without a prompt', (tester) async {
    addTearDown(tester.view.reset);
    await pushForm(
      tester,
      ActivityFormDialog(
        title: 'Edit Activity',
        actionLabel: 'Save',
        planTimeZone: 'UTC',
        activity: Activity(
          planId: 'plan-1',
          name: 'Lunch',
          type: ActivityType.dining,
          typeLabel: 'dining',
          location: 'Cafe Paris',
          googlePlaceId: 'place-cafe',
          startTime: DateTime.utc(2026, 6, 1, 12),
          endTime: DateTime.utc(2026, 6, 1, 13),
          duration: const Duration(minutes: 60),
        ),
      ),
    );

    expect(find.text('Edit (Dining)'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('activity-location'))).style?.fontStyle,
      FontStyle.italic,
    );
    await leaveForm(tester);
    expect(find.text('Leave this activity?'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a real edit still asks before leaving', (tester) async {
    addTearDown(tester.view.reset);
    await pushForm(
      tester,
      ActivityFormDialog(
        title: 'Edit Activity',
        actionLabel: 'Save',
        planTimeZone: 'UTC',
        activity: Activity(
          planId: 'plan-1',
          name: 'Lunch',
          type: ActivityType.dining,
          typeLabel: 'dining',
        ),
      ),
    );

    final name = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'Name',
    );
    await tester.enterText(name, 'Lunch late');
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.text('Leave this activity?'), findsOneWidget);
    expect(find.text('This activity has unsaved changes.'), findsOneWidget);
    expect(find.text('Save updates'), findsOneWidget);
    expect(find.text('Stay on form'), findsOneWidget);
    expect(find.text('Leave without saving'), findsOneWidget);

    await tester.tap(find.text('Stay on form'));
    await tester.pumpAndSettle();
    expect(find.text('Leave this activity?'), findsNothing);
    expect(tester.widget<TextField>(name).controller?.text, 'Lunch late');

    await tester.enterText(name, 'Lunch');
    await tester.pump();
    await leaveForm(tester);
    expect(find.text('Leave this activity?'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('choosing a type on create is not an edit', (tester) async {
    addTearDown(tester.view.reset);
    await pushForm(
      tester,
      const ActivityFormDialog(
        title: 'Edit Activity',
        actionLabel: 'Add',
        planTimeZone: 'UTC',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Dining'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('New (Dining)'), findsOneWidget);
    await leaveForm(tester);
    expect(find.text('Leave this activity?'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a new activity with a typed name still asks before leaving', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pushForm(
      tester,
      const ActivityFormDialog(
        title: 'Edit Activity',
        actionLabel: 'Add',
        planTimeZone: 'UTC',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Drive'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    final name = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'Name',
    );
    await tester.enterText(name, 'Airport run');
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Save updates'), findsOneWidget);
    expect(find.text('Leave without saving'), findsOneWidget);
  });

  testWidgets('a read-only duration is plain text and leaves without a prompt', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pushForm(
      tester,
      ActivityFormDialog(
        title: 'Activity',
        actionLabel: 'Save',
        planTimeZone: 'UTC',
        readOnly: true,
        activity: Activity(
          planId: 'plan-1',
          name: 'Lunch',
          type: ActivityType.dining,
          typeLabel: 'dining',
          startTime: DateTime.utc(2026, 6, 1, 12),
          duration: const Duration(minutes: 90),
        ),
      ),
    );

    final duration = tester.widget<Text>(find.byKey(const ValueKey('duration-display')));
    expect(duration.data, '1:30');
    expect(duration.style?.fontSize, 14);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('activity-start-zone-clock'))).style?.fontSize,
      duration.style?.fontSize,
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('duration-display')),
        matching: find.byType(InputDecorator),
      ),
      findsNothing,
    );

    await leaveForm(tester);
    expect(find.text('Leave this activity?'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('opening a flight does not prompt after the airline fill', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final savedAirlines = airlineCatalog.airlines;
    final savedAt = airlineCatalog.fetchedAt;
    addTearDown(() {
      airlineCatalog.airlines = savedAirlines;
      airlineCatalog.fetchedAt = savedAt;
    });
    airlineCatalog.airlines = const [
      Airline(iata: 'DL', icao: 'DAL', name: 'Delta Air Lines', active: true),
    ];
    airlineCatalog.fetchedAt = DateTime.utc(2026, 6, 1);

    await pushForm(
      tester,
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => UserProvider()),
          ChangeNotifierProvider(create: (_) => PlanProvider()),
        ],
        child: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          activity: Activity(
            planId: 'plan-1',
            name: 'DL 100',
            type: ActivityType.flight,
            typeLabel: 'flight',
            legs: const [
              FlightLeg(
                origin: 'New York',
                originCode: 'JFK',
                destination: 'Chicago',
                destinationCode: 'ORD',
                flightNumber: 'DL100',
                originTimeZone: 'UTC',
                destinationTimeZone: 'UTC',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit (Flight)'), findsOneWidget);
    expect(fieldOrText(tester, 'leg-1-airline'), 'Delta Air Lines');
    await leaveForm(tester);
    expect(find.text('Leave this activity?'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a tapped type stays highlighted on the picker and the form', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await openCreate(tester);

    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Dining')).selected,
      isFalse,
    );

    final diningTile = find.widgetWithText(ListTile, 'Dining');
    await tester.ensureVisible(diningTile);
    await tester.tap(diningTile);
    await tester.pump();
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Dining')).selected,
      isTrue,
    );
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Drive')).selected,
      isFalse,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Dining'),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );

    final driveTile = find.widgetWithText(ListTile, 'Drive');
    await tester.ensureVisible(driveTile);
    await tester.tap(driveTile);
    await tester.pump();
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Drive')).selected,
      isTrue,
    );
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Dining')).selected,
      isFalse,
    );

    await tester.ensureVisible(find.widgetWithText(ListTile, 'Dining'));
    await tester.tap(find.widgetWithText(ListTile, 'Dining'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('New (Dining)'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-type-selected')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.text('Dining'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Dining')).selected,
      isTrue,
    );
    await tester.ensureVisible(find.widgetWithText(ListTile, 'Drive'));
    await tester.tap(find.widgetWithText(ListTile, 'Drive'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('New (Drive)'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.text('Drive'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.text('Dining'),
      ),
      findsNothing,
    );
  });

  testWidgets('edit shows the current type as selected', (tester) async {
    addTearDown(tester.view.reset);
    await pumpEdit(
      tester,
      Activity(
        planId: 'plan-1',
        name: 'Lunch',
        type: ActivityType.dining,
        typeLabel: 'dining',
        startTime: DateTime.utc(2026, 6, 1, 12),
        endTime: DateTime.utc(2026, 6, 1, 13),
        startTimeZone: 'UTC',
        endTimeZone: 'UTC',
      ),
    );

    expect(find.text('Edit (Dining)'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-type-selected')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.text('Dining'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Dining')).selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('activity-type-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Edit (Dining)'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.text('Dining'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('canceling create clears the type selection', (tester) async {
    addTearDown(tester.view.reset);
    Object? popped = 'pending';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () async {
                  popped = await Navigator.of(context).push<Object?>(
                    MaterialPageRoute(
                      builder: (context) => const ActivityFormDialog(
                        title: 'Edit Activity',
                        actionLabel: 'Add',
                        planTimeZone: 'UTC',
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Dining'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-type-selected')), findsOneWidget);

    await leaveForm(tester);
    expect(popped, isNull);
    expect(find.byKey(const ValueKey('activity-type-selected')), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('saving a new activity clears the type selection', (tester) async {
    addTearDown(tester.view.reset);
    Object? popped;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => UserProvider()),
          ChangeNotifierProvider(create: (_) => PlanProvider()),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  onPressed: () async {
                    popped = await Navigator.of(context).push<Object?>(
                      MaterialPageRoute(
                        builder: (context) => ActivityFormDialog(
                          title: 'Edit Activity',
                          actionLabel: 'Add',
                          planTimeZone: 'UTC',
                          initialStart: DateTime.utc(2026, 6, 1, 8),
                          initialEnd: DateTime.utc(2026, 6, 1, 9),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(ListTile, 'Dining'));
    await tester.tap(find.widgetWithText(ListTile, 'Dining'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-type-selected')), findsOneWidget);

    final name = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'Name',
    );
    await tester.enterText(name, 'Lunch');
    await tester.pump();
    await tester.tap(find.widgetWithIcon(IconButton, Icons.save));
    await tester.pumpAndSettle();

    expect(popped, isNotNull);
    expect(find.byKey(const ValueKey('activity-type-selected')), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('wide layout keeps the chosen type highlighted', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () {
                  Navigator.of(context).push<Object?>(
                    MaterialPageRoute(
                      builder: (context) => const ActivityFormDialog(
                        title: 'Edit Activity',
                        actionLabel: 'Add',
                        planTimeZone: 'UTC',
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final dining = find.widgetWithText(ListTile, 'Dining');
    await tester.ensureVisible(dining);
    await tester.tap(dining);
    await tester.pump();
    expect(tester.widget<ListTile>(dining).selected, isTrue);
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('New (Dining)'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-type-selected')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.text('Dining'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the type picker shows distinct Boating and Ferry icons', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await openCreate(tester);

    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Boating'),
        matching: find.byIcon(Icons.sailing),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Ferry'),
        matching: find.byIcon(Icons.directions_ferry),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Train'),
        matching: find.byIcon(Icons.train),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Cruise'),
        matching: find.byIcon(Icons.directions_boat),
      ),
      findsOneWidget,
    );

    final boating = find.widgetWithText(ListTile, 'Boating');
    await tester.ensureVisible(boating);
    await tester.tap(boating);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.byIcon(Icons.sailing),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final ferry = find.widgetWithText(ListTile, 'Ferry');
    await tester.ensureVisible(ferry);
    await tester.tap(ferry);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.byIcon(Icons.directions_ferry),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.byIcon(Icons.sailing),
      ),
      findsNothing,
    );
  });

  testWidgets('the type picker shows distinct Activity, Attraction, and Tour icons', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await openCreate(tester);

    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Activity'),
        matching: find.byIcon(Icons.local_activity),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Attraction'),
        matching: find.byIcon(Icons.museum),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Tour'),
        matching: find.byIcon(Icons.hiking),
      ),
      findsOneWidget,
    );

    final activity = find.widgetWithText(ListTile, 'Activity');
    await tester.ensureVisible(activity);
    await tester.tap(activity);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.byIcon(Icons.local_activity),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final attraction = find.widgetWithText(ListTile, 'Attraction');
    await tester.ensureVisible(attraction);
    await tester.tap(attraction);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.byIcon(Icons.museum),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final tour = find.widgetWithText(ListTile, 'Tour');
    await tester.ensureVisible(tour);
    await tester.tap(tour);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.byIcon(Icons.hiking),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-type-selected')),
        matching: find.byIcon(Icons.museum),
      ),
      findsNothing,
    );
  });

  testWidgets('Activity shows an editable Location field', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          activity: Activity(
            planId: 'plan-1',
            name: 'Museum visit',
            type: ActivityType.activity,
            typeLabel: 'activity',
            location: 'Louvre',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Edit (Activity)'), findsOneWidget);
    final location = find.byKey(const ValueKey('activity-location'));
    expect(location, findsOneWidget);
    expect(tester.widget<TextField>(location).enabled, isTrue);
    expect(tester.widget<TextField>(location).controller?.text, 'Louvre');
    expect(find.text('Find\nName'), findsOneWidget);

    await tester.enterText(location, 'Orsay');
    await tester.pump();
    expect(tester.widget<TextField>(location).controller?.text, 'Orsay');
  });

  testWidgets('a read-only Activity still shows Location', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          readOnly: true,
          activity: Activity(
            planId: 'plan-1',
            name: 'Museum visit',
            type: ActivityType.activity,
            typeLabel: 'activity',
            location: 'Louvre',
            googlePlaceId: 'place-louvre',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final location = find.byKey(const ValueKey('activity-location'));
    expect(location, findsOneWidget);
    expect(tester.widget<TextField>(location).enabled, isFalse);
    expect(tester.widget<TextField>(location).controller?.text, 'Louvre');
    expect(find.text('Find\nName'), findsNothing);
    expect(find.text('Change\nName'), findsNothing);
  });

  testWidgets('Activity shows URL Links and can add or remove them', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          linkTitleFetcher: (url) async => 'Fetched title',
          activity: Activity(
            planId: 'plan-1',
            name: 'Museum visit',
            type: ActivityType.activity,
            typeLabel: 'activity',
            urlLinks: [
              UrlLink(
                linkUrl: 'https://example.com/tickets',
                linkTitle: 'Tickets',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Edit (Activity)'), findsOneWidget);
    expect(find.text('URL Links'), findsOneWidget);
    expect(find.text('Tickets'), findsOneWidget);
    expect(find.text('Add link'), findsOneWidget);

    await tester.tap(find.byTooltip('Remove link'));
    await tester.pump();
    expect(find.text('Tickets'), findsNothing);

    await tester.tap(find.text('Add link'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('add-link-url')),
      'https://example.com/guide',
    );
    await tester.tap(find.text('Look up title'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('add-link-title')),
      'Guide',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Guide'), findsOneWidget);
    expect(find.byTooltip('Remove link'), findsOneWidget);
  });

  testWidgets('a read-only Activity shows links and cannot edit them', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          readOnly: true,
          activity: Activity(
            planId: 'plan-1',
            name: 'Museum visit',
            type: ActivityType.activity,
            typeLabel: 'activity',
            urlLinks: [
              UrlLink(
                linkUrl: 'https://example.com/tickets',
                linkTitle: 'Tickets',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('URL Links'), findsOneWidget);
    expect(find.text('Tickets'), findsOneWidget);
    expect(find.text('Add link'), findsNothing);
    expect(find.byTooltip('Remove link'), findsNothing);
  });

  testWidgets('changing to or from Activity keeps URL Links', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          activity: Activity(
            planId: 'plan-1',
            name: 'Lunch',
            type: ActivityType.dining,
            typeLabel: 'dining',
            urlLinks: [
              UrlLink(
                linkUrl: 'https://example.com/menu',
                linkTitle: 'Menu',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Menu'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final activityType = find.widgetWithText(ListTile, 'Activity');
    await tester.ensureVisible(activityType);
    await tester.tap(activityType);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('Edit (Activity)'), findsOneWidget);
    expect(find.text('URL Links'), findsOneWidget);
    expect(find.text('Menu'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final dining = find.widgetWithText(ListTile, 'Dining');
    await tester.ensureVisible(dining);
    await tester.tap(dining);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('Edit (Dining)'), findsOneWidget);
    expect(find.text('URL Links'), findsOneWidget);
    expect(find.text('Menu'), findsOneWidget);
  });

  testWidgets('changing to or from Activity keeps Location', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          activity: Activity(
            planId: 'plan-1',
            name: 'Lunch',
            type: ActivityType.dining,
            typeLabel: 'dining',
            location: 'Cafe Paris',
            googlePlaceId: 'place-cafe',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('activity-location'))).controller?.text,
      'Cafe Paris',
    );

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final activityType = find.widgetWithText(ListTile, 'Activity');
    await tester.ensureVisible(activityType);
    await tester.tap(activityType);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('Edit (Activity)'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('activity-location'))).controller?.text,
      'Cafe Paris',
    );
    expect(find.text('Change\nName'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    final dining = find.widgetWithText(ListTile, 'Dining');
    await tester.ensureVisible(dining);
    await tester.tap(dining);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('activity-type-ok')));
    await tester.pumpAndSettle();

    expect(find.text('Edit (Dining)'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('activity-location'))).controller?.text,
      'Cafe Paris',
    );
  });

  testWidgets('a duration longer than 24 hours shows days on the form', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          activity: Activity(
            planId: 'plan-1',
            name: 'Conference',
            type: ActivityType.activity,
            typeLabel: 'activity',
            startTime: DateTime.utc(2026, 6, 1, 8),
            endTime: DateTime.utc(2026, 6, 4, 18, 17),
            duration: const Duration(days: 3, hours: 10, minutes: 17),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('duration-days'))).controller?.text,
      '3',
    );
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('duration-hours'))).controller?.text,
      '10',
    );
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('duration-minutes'))).controller?.text,
      '17',
    );
  });

  testWidgets('a read-only long duration uses the day format', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: 'Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          readOnly: true,
          activity: Activity(
            planId: 'plan-1',
            name: 'Conference',
            type: ActivityType.activity,
            typeLabel: 'activity',
            startTime: DateTime.utc(2026, 6, 1, 8),
            endTime: DateTime.utc(2026, 6, 4, 18, 17),
            duration: const Duration(days: 3, hours: 10, minutes: 17),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('duration-display'))).data,
      '3D 10h 17m',
    );
  });
}

Future<void> pushForm(WidgetTester tester, Widget form) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 2400);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          return Scaffold(
            body: TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => form),
                );
              },
              child: const Text('Open'),
            ),
          );
        },
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Future<void> leaveForm(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

String fieldOrText(WidgetTester tester, String key) {
  final widget = tester.widget(find.byKey(ValueKey(key)));
  if (widget is TextField) return widget.controller?.text ?? '';
  if (widget is Text) return widget.data ?? '';
  throw StateError('No text for $key');
}

Future<void> typePrefix(WidgetTester tester, String text) async {
  for (final rune in text.toLowerCase().runes) {
    await tester.sendKeyEvent(
      LogicalKeyboardKey(rune),
      character: String.fromCharCode(rune),
    );
    await tester.pump();
  }
}
