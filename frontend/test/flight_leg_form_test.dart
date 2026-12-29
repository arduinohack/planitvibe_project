import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/models/airline.dart';
import 'package:planitvibe_frontend/models/airport.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';
import 'package:planitvibe_frontend/utils/airline_catalog.dart';
import 'package:planitvibe_frontend/utils/airport_catalog.dart';
import 'package:planitvibe_frontend/utils/airports.dart';
import 'package:provider/provider.dart';

void main() {
  late List<Airport> savedAirports;
  late DateTime? savedAirportsAt;
  late List<Airline> savedAirlines;
  late DateTime? savedAirlinesAt;

  setUp(() {
    savedAirports = airportCatalog.airports;
    savedAirportsAt = airportCatalog.fetchedAt;
    savedAirlines = airlineCatalog.airlines;
    savedAirlinesAt = airlineCatalog.fetchedAt;
    airportCatalog.airports = const [
      Airport(code: 'JFK', name: 'John F Kennedy', city: 'New York'),
      Airport(code: 'ORD', name: "Chicago O'Hare", city: 'Chicago'),
      Airport(code: 'LHR', name: 'Heathrow', city: 'London'),
    ];
    airportCatalog.fetchedAt = DateTime.now();
    airlineCatalog.airlines = const [
      Airline(iata: 'DL', icao: 'DAL', name: 'Delta Air Lines', active: true),
      Airline(iata: 'UA', icao: 'UAL', name: 'United Airlines', active: true),
    ];
    airlineCatalog.fetchedAt = DateTime.now();
  });

  tearDown(() {
    airportCatalog.airports = savedAirports;
    airportCatalog.fetchedAt = savedAirportsAt;
    airlineCatalog.airlines = savedAirlines;
    airlineCatalog.fetchedAt = savedAirlinesAt;
  });

  testWidgets('a leg shows its label, duration, places, and gate', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpFlight(
      tester,
      flight(<FlightLeg>[
        const FlightLeg(
          origin: 'New York',
          originCode: 'JFK',
          destination: 'Nowhere',
          destinationCode: 'ZZZ',
          flightNumber: 'DL100',
          durationMinutes: 150,
        ),
      ]),
    );

    expect(find.text('Edit (Flight)'), findsOneWidget);
    expect(find.text('Leg 1'), findsOneWidget);
    expect(find.text('Leg 2'), findsNothing);
    expect(find.text('Flight number'), findsOneWidget);
    expect(find.text('Airline'), findsOneWidget);
    expect(find.text('Duration'), findsWidgets);
    expect(find.text('Departing'), findsNothing);
    expect(find.text('Departure'), findsNWidgets(2));
    expect(find.text('Arrival'), findsNWidgets(2));
    expect(find.text('Departing code'), findsNothing);
    expect(find.text('Arrival code'), findsNothing);
    expect(find.text('Airport Code'), findsNWidgets(2));
    expect(find.text('Airport Name'), findsNWidgets(2));
    expect(find.text('Airport'), findsNothing);
    expect(find.text('Gate'), findsNWidgets(2));
    expectFullLabel(tester, 'Airport Code');
    expect(fieldText(tester, 'leg-1-duration-hours'), '2');
    expect(fieldText(tester, 'leg-1-duration-minutes'), '30');
    expect(tester.widget(find.byKey(const ValueKey('leg-1-duration-hours'))), isA<Text>());
    expect(tester.widget(find.byKey(const ValueKey('leg-1-duration-minutes'))), isA<Text>());
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('leg-1-duration-hours'))).style?.fontSize,
      tester.widget<TextField>(find.byKey(const ValueKey('leg-1-flight-number'))).style?.fontSize,
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('leg-1-duration-hours'))).style?.fontSize,
      tester.widget<TextField>(find.byKey(const ValueKey('leg-1-airline'))).style?.fontSize,
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('leg-1-duration-hours')),
        matching: find.byType(InputDecorator),
      ),
      findsNothing,
    );
    final durationHours = tester.getTopLeft(
      find.byKey(const ValueKey('leg-1-duration-hours')),
    );
    final durationLabels = find.text('Duration');
    var durationLabelOnLeft = false;
    for (var i = 0; i < durationLabels.evaluate().length; i++) {
      final label = tester.getTopLeft(durationLabels.at(i));
      if (label.dx < durationHours.dx && (label.dy - durationHours.dy).abs() < 24) {
        durationLabelOnLeft = true;
      }
    }
    expect(durationLabelOnLeft, isTrue);
    expect(
      (tester.getTopLeft(find.text('Flight number')).dy -
              tester.getTopLeft(find.text('Airline')).dy)
          .abs(),
      lessThan(24),
    );
    expect(find.text('Service provider'), findsNothing);
    expect(find.text('Search Places'), findsNothing);
    expect(find.text('Selected place'), findsNothing);
    expect(
      (tester.getTopLeft(find.byKey(const ValueKey('leg-1-departure-clock'))).dy -
              tester.getTopLeft(find.byKey(const ValueKey('leg-1-departure|UTC'))).dy)
          .abs(),
      lessThan(20),
    );
    expect(
      (tester.getTopLeft(find.byKey(const ValueKey('leg-1-arrival-clock'))).dy -
              tester.getTopLeft(find.byKey(const ValueKey('leg-1-arrival|UTC'))).dy)
          .abs(),
      lessThan(20),
    );
    expect(fieldText(tester, 'leg-1-airline'), 'Delta Air Lines');
    expect(fieldEnabled(tester, 'leg-1-airline'), isTrue);
    expect(find.byKey(const ValueKey('leg-1-depart-places')), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-arrival-places')), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-depart-find-place')), findsOneWidget);
    expect(find.text('Find\nName'), findsOneWidget);
    expect(find.byKey(const ValueKey('leg-1-arrival-find-place')), findsNothing);
    expect(fieldFont(tester, 'leg-1-depart-name'), isNot(FontStyle.italic));
    expect(find.byKey(const ValueKey('leg-1-depart-gate')), findsOneWidget);
    expect(find.byKey(const ValueKey('leg-1-depart-baggage')), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-arrival-gate')), findsOneWidget);
    expect(find.byKey(const ValueKey('leg-1-arrival-baggage')), findsNothing);
    expect(find.text('Baggage claim'), findsNothing);
    final departClock = find.byKey(const ValueKey('leg-1-departure-clock'));
    final arriveClock = find.byKey(const ValueKey('leg-1-arrival-clock'));
    expect(
      (tester.getTopLeft(departClock).dx - tester.getTopLeft(arriveClock).dx).abs(),
      lessThan(1),
    );
    final codeBox = tester.getRect(labeledFields('Airport Code').at(0));
    final nameBox = tester.getRect(find.byKey(const ValueKey('leg-1-depart-name')));
    final arriveName = tester.getRect(find.byKey(const ValueKey('leg-1-arrival-name')));
    final placeBox = tester.getRect(
      find.byKey(const ValueKey('leg-1-depart-find-place')),
    );
    final clockBox = tester.getRect(departClock);
    final zoneBox = tester.getRect(find.byKey(const ValueKey('leg-1-departure|UTC')));
    final gateBox = tester.getRect(find.byKey(const ValueKey('leg-1-depart-gate')));
    expect(nameBox.left, greaterThan(codeBox.right - 1));
    expect(nameBox.left, lessThan(codeBox.right + 8));
    expect(placeBox.left, greaterThan(nameBox.right - 1));
    expect(placeBox.left, lessThan(nameBox.right + 8));
    expect(gateBox.left, greaterThan(placeBox.right - 1));
    expect(gateBox.left, lessThan(placeBox.right + 8));
    expect(clockBox.left, greaterThan(gateBox.right - 1));
    expect(clockBox.left, lessThan(gateBox.right + 16));
    expect(zoneBox.left, greaterThan(clockBox.left));
    expect((nameBox.width - arriveName.width).abs(), lessThan(1));
    expect((nameBox.left - arriveName.left).abs(), lessThan(1));
    await tester.ensureVisible(find.text('Add leg'));
    final addLeg = tester.getRect(find.text('Add leg'));
    final confirm = tester.getRect(find.text('Confirmation / Booking Reference'));
    expect(
      addLeg.top - tester.getBottomLeft(find.byKey(const ValueKey('leg-1-arrival-gate'))).dy,
      greaterThan(16),
    );
    expect(confirm.top - addLeg.bottom, greaterThan(16));
    expectRowBottoms(tester, [
      labeledFields('Airport Code').at(0),
      find.byKey(const ValueKey('leg-1-depart-name')),
      find.byKey(const ValueKey('leg-1-depart-find-place')),
      departClock,
      find.byKey(const ValueKey('leg-1-departure|UTC')),
      find.byKey(const ValueKey('leg-1-depart-gate')),
    ]);
    expectRowBottoms(tester, [
      labeledFields('Airport Code').at(1),
      find.byKey(const ValueKey('leg-1-arrival-name')),
      arriveClock,
      find.byKey(const ValueKey('leg-1-arrival|UTC')),
      find.byKey(const ValueKey('leg-1-arrival-gate')),
    ]);

    await tester.tap(find.byKey(const ValueKey('activity-type-title')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Flight'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity-type-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Edit (Flight)'), findsOneWidget);
    expect(find.text('Flight number'), findsOneWidget);

    airportCatalog.airports = const [];
    await pumpFlight(
      tester,
      flight(<FlightLeg>[
        const FlightLeg(
          origin: 'New York',
          originCode: 'JFK',
          destination: 'Nowhere',
          destinationCode: 'ZZZ',
          flightNumber: 'DL100',
          durationMinutes: 150,
        ),
      ]),
    );
    expect(find.byKey(const ValueKey('leg-1-depart-places')), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-arrival-places')), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-depart-find-place')), findsNothing);
  });

  testWidgets('a known code shows the airport name', (tester) async {
    addTearDown(tester.view.reset);
    await pumpFlight(
      tester,
      flight(const [FlightLeg(flightNumber: 'DL100')]),
    );

    expectFullLabel(tester, 'Airport Code');
    await enterLabeled(tester, 'Airport Code', 0, 'JFK');
    expect(fieldText(tester, 'leg-1-depart-name'), 'John F Kennedy');
    expect(find.byKey(const ValueKey('leg-1-depart-find-place')), findsOneWidget);
    expect(find.byKey(const ValueKey('leg-1-depart-places')), findsNothing);
  });

  testWidgets('a long airport name stays clipped and the time fills the right', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    const longName = 'Hartsfield-Jackson Atlanta International Airport';
    await pumpFlight(
      tester,
      flight(const [
        FlightLeg(
          origin: 'Paris',
          originCode: 'CDG',
          destination: longName,
          destinationCode: 'ATL',
          flightNumber: 'DL100',
        ),
      ]),
      size: const Size(800, 2400),
    );

    expect(fieldText(tester, 'leg-1-depart-name'), 'Paris');
    expect(fieldText(tester, 'leg-1-arrival-name'), longName);

    final departGate = tester.getRect(find.byKey(const ValueKey('leg-1-depart-gate')));
    final departClock = tester.getRect(find.byKey(const ValueKey('leg-1-departure-clock')));
    final departTime = tester.getRect(
      find
          .ancestor(
            of: find.byKey(const ValueKey('leg-1-departure-clock')),
            matching: find.byType(Column),
          )
          .first,
    );
    final departRow = tester.getRect(
      find
          .ancestor(
            of: find.byKey(const ValueKey('leg-1-depart-gate')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Row && widget.crossAxisAlignment == CrossAxisAlignment.end,
            ),
          )
          .first,
    );
    expect((departRow.right - departTime.right).abs(), lessThan(2));
    expect(departTime.width, greaterThan(departGate.width));
    expect(departClock.left, greaterThan(departGate.right));
    expect(
      (tester.getTopLeft(find.byKey(const ValueKey('leg-1-departure-clock'))).dx -
              tester.getTopLeft(find.byKey(const ValueKey('leg-1-arrival-clock'))).dx)
          .abs(),
      lessThan(1),
    );

    final shortName = tester.getRect(find.byKey(const ValueKey('leg-1-depart-name')));
    final longBox = tester.getRect(find.byKey(const ValueKey('leg-1-arrival-name')));
    expect((shortName.width - longBox.width).abs(), lessThan(1));
    expect((shortName.left - longBox.left).abs(), lessThan(1));
    // Wider than the old half-of-slack name (~225px on this 800px surface).
    expect(shortName.width, greaterThan(300));
    expect(departGate.left, greaterThan(shortName.right));
    final painter = TextPainter(
      text: const TextSpan(text: longName, style: TextStyle(fontSize: 13)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    expect(longBox.width + 24, lessThan(painter.width));
    painter.dispose();
    expectFullLabel(tester, 'Gate');
  });

  testWidgets('the departure clock shows the date, time, and zone', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpFlight(
      tester,
      flight([
        FlightLeg(
          origin: 'John F Kennedy',
          originCode: 'JFK',
          originTimeZone: 'America/New_York',
          departure: DateTime.utc(2026, 2, 7, 15),
          flightNumber: 'DL100',
        ),
      ]),
      timeFormat: '12',
      size: const Size(800, 2400),
    );

    final clock = tester.widget<Text>(find.text('2/7 10:00 am'));
    expect(clock.style?.fontSize, 14);
    expectShownText(tester, find.text('2/7 10:00 am'));
    final zone = find.descendant(
      of: find.byKey(const ValueKey('leg-1-departure|America/New_York')),
      matching: find.text('EST'),
    );
    expect(tester.widget<Text>(zone).style?.fontSize, 14);
    expectShownText(tester, zone);
    final startZone = find.descendant(
      of: find.byKey(const ValueKey('activity-start-zone|America/New_York')),
      matching: find.text('EST'),
    );
    expect(tester.widget<Text>(startZone).style?.fontSize, 14);
    expectShownText(tester, startZone);
    expectFullLabel(tester, 'Airport Code');
  });

  testWidgets('a stored Place ID makes the name italic and enables Places', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    airportCatalog.airports = const [
      Airport(
        code: 'JFK',
        name: 'John F Kennedy',
        city: 'New York',
        googlePlaceId: 'place-jfk',
      ),
    ];
    await pumpFlight(
      tester,
      flight(const [
        FlightLeg(
          origin: 'John F Kennedy',
          originCode: 'JFK',
          flightNumber: 'DL100',
        ),
      ]),
    );

    expect(fieldText(tester, 'leg-1-depart-name'), 'John F Kennedy');
    expect(fieldFont(tester, 'leg-1-depart-name'), FontStyle.italic);
    expect(find.byKey(const ValueKey('leg-1-depart-places')), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-depart-change-place')), findsOneWidget);
    expect(find.text('Change\nName'), findsOneWidget);
    expect(find.byKey(const ValueKey('leg-1-depart-find-place')), findsNothing);
  });

  testWidgets('a guest can open Places and cannot change the Place ID', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    airportCatalog.airports = const [
      Airport(
        code: 'JFK',
        name: 'John F Kennedy',
        city: 'New York',
        googlePlaceId: 'place-jfk',
      ),
    ];
    await pumpFlight(
      tester,
      flight(const [
        FlightLeg(
          origin: 'John F Kennedy',
          originCode: 'JFK',
          flightNumber: 'DL100',
        ),
      ]),
      readOnly: true,
    );

    expect(find.text('Edit Activity'), findsOneWidget);
    expect(find.byKey(const ValueKey('activity-type-title')), findsNothing);
    expect(fieldFont(tester, 'leg-1-depart-name'), FontStyle.italic);
    expect(find.byKey(const ValueKey('leg-1-depart-places')), findsNothing);
    expect(find.text('Places'), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-depart-change-place')), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-depart-find-place')), findsNothing);
  });

  testWidgets('Find place stores the Place ID and the name becomes italic', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    final plans = _AirportPlans();
    await pumpFlight(
      tester,
      flight(const [
        FlightLeg(
          origin: 'John F Kennedy',
          originCode: 'JFK',
          flightNumber: 'DL100',
        ),
      ]),
      plans: plans,
    );

    expect(find.byKey(const ValueKey('leg-1-depart-find-place')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('leg-1-depart-find-place')));
    await tester.tap(find.byKey(const ValueKey('leg-1-depart-find-place')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.text('Search Places'), findsOneWidget);
    expect(
      tester.widget<TextField>(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Search places',
        ),
      ).controller?.text,
      'John F Kennedy',
    );
    await tester.tap(find.text('JFK Airport'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(plans.code, 'JFK');
    expect(plans.placeId, 'place-jfk');
    expect(
      airportForCompletedCode(airportCatalog.airports, 'JFK')?.googlePlaceId,
      'place-jfk',
    );
    expect(fieldFont(tester, 'leg-1-depart-name'), FontStyle.italic);
    expect(find.byKey(const ValueKey('leg-1-depart-places')), findsNothing);
    expect(find.byKey(const ValueKey('leg-1-depart-change-place')), findsOneWidget);
    expect(find.text('Change\nName'), findsOneWidget);
    expect(find.byKey(const ValueKey('leg-1-depart-find-place')), findsNothing);
    expect(find.text('Search Places'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Search places',
      ),
      findsNothing,
    );
  });

  testWidgets('the same designator locks the next airline until override', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpFlight(
      tester,
      flight(const [
        FlightLeg(
          origin: 'New York',
          originCode: 'JFK',
          destination: 'Chicago',
          destinationCode: 'ORD',
          flightNumber: 'DL100',
        ),
        FlightLeg(
          origin: 'Chicago',
          originCode: 'ORD',
          destination: 'London',
          destinationCode: 'LHR',
          flightNumber: 'DL200',
        ),
      ]),
    );

    expect(find.text('Leg 1'), findsOneWidget);
    expect(find.text('Leg 2'), findsOneWidget);
    expect(fieldText(tester, 'leg-1-airline'), 'Delta Air Lines');
    expect(fieldEnabled(tester, 'leg-1-airline'), isTrue);
    expect(fieldText(tester, 'leg-2-airline'), 'Delta Air Lines');
    expect(fieldEnabled(tester, 'leg-2-airline'), isFalse);
    expect(find.byKey(const ValueKey('leg-2-airline-override')), findsOneWidget);

    await enterField(tester, 'leg-2-flight-number', 'UA100');
    expect(fieldText(tester, 'leg-2-airline'), 'United Airlines');
    expect(fieldEnabled(tester, 'leg-2-airline'), isTrue);
    expect(find.byKey(const ValueKey('leg-2-airline-override')), findsNothing);

    await enterField(tester, 'leg-2-flight-number', 'DL300');
    expect(fieldText(tester, 'leg-2-airline'), 'Delta Air Lines');
    expect(fieldEnabled(tester, 'leg-2-airline'), isFalse);

    await tester.ensureVisible(
      find.byKey(const ValueKey('leg-2-airline-override')),
    );
    await tester.tap(find.byKey(const ValueKey('leg-2-airline-override')));
    await tester.pump();
    expect(fieldEnabled(tester, 'leg-2-airline'), isTrue);
    expect(find.byKey(const ValueKey('leg-2-airline-override')), findsNothing);

    await enterField(tester, 'leg-2-airline', 'My Airline');
    await enterField(tester, 'leg-1-airline', 'Delta Custom');
    expect(fieldText(tester, 'leg-2-airline'), 'My Airline');

    await tester.ensureVisible(find.text('Add leg'));
    await tester.tap(find.text('Add leg'));
    await tester.pump();
    await enterField(tester, 'leg-3-flight-number', 'DL400');
    expect(fieldText(tester, 'leg-3-airline'), 'My Airline');
    expect(fieldEnabled(tester, 'leg-3-airline'), isFalse);
  });

  testWidgets('the next departure follows the previous arrival until edited', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpFlight(
      tester,
      flight(const [
        FlightLeg(
          origin: 'New York',
          originCode: 'JFK',
          destination: 'Chicago',
          destinationCode: 'ORD',
          flightNumber: 'DL100',
        ),
      ]),
    );

    await tester.ensureVisible(find.text('Add leg'));
    await tester.tap(find.text('Add leg'));
    await tester.pump();

    expect(find.text('Leg 2'), findsOneWidget);
    expect(fieldText(tester, 'leg-2-depart-name'), 'Chicago');
    expect(labeledText(tester, 'Airport Code', 2), 'ORD');

    await enterLabeled(tester, 'Airport Code', 1, 'LHR');
    expect(fieldText(tester, 'leg-1-arrival-name'), 'Heathrow');
    expect(fieldText(tester, 'leg-2-depart-name'), 'Heathrow');
    expect(labeledText(tester, 'Airport Code', 2), 'LHR');

    await enterField(tester, 'leg-2-depart-name', 'Boston');
    await enterField(tester, 'leg-1-arrival-name', 'Paris');
    expect(fieldText(tester, 'leg-2-depart-name'), 'Boston');
    expect(labeledText(tester, 'Airport Code', 2), 'LHR');
  });

  testWidgets('leg duration stays read-only while activity times are locked', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpFlight(
      tester,
      flight([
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
      ]),
    );

    expect(
      tester.widget<Text>(find.byKey(const ValueKey('activity-start-zone-clock'))).data,
      '06/01  12:00',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('activity-start-zone-clock')))
          .style
          ?.fontSize,
      14,
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('activity-end-zone-clock'))).data,
      '06/01  20:00',
    );
    expect(find.text('8:00'), findsOneWidget);
    expect(find.byKey(const ValueKey('override-activity-times')), findsOneWidget);
    expect(tester.widget(find.byKey(const ValueKey('duration-display'))), isA<Text>());
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('duration-display'))).style?.fontSize,
      14,
    );
    expect(tester.widget(find.byKey(const ValueKey('leg-1-duration-hours'))), isA<Text>());
    expect(tester.widget(find.byKey(const ValueKey('leg-2-duration-hours'))), isA<Text>());
    expect(fieldText(tester, 'leg-2-duration-hours'), '8');
    expect(fieldText(tester, 'leg-2-duration-minutes'), '0');
    expect(find.text('8:00'), findsOneWidget);
  });
}

Activity flight(List<FlightLeg> legs) {
  return Activity(
    planId: 'plan-1',
    name: 'AA 100',
    type: ActivityType.flight,
    typeLabel: 'flight',
    legs: legs,
  );
}

Future<void> pumpFlight(
  WidgetTester tester,
  Activity activity, {
  PlanProvider? plans,
  bool readOnly = false,
  String timeFormat = '24',
  Size size = const Size(400, 2400),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider(create: (_) => plans ?? PlanProvider()),
      ],
      child: MaterialApp(
        home: ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          timeFormat: timeFormat,
          readOnly: readOnly,
          activity: activity,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

String fieldText(WidgetTester tester, String key) {
  final widget = tester.widget(find.byKey(ValueKey(key)));
  if (widget is TextField) return widget.controller?.text ?? '';
  if (widget is Text) return widget.data ?? '';
  throw StateError('No text for $key');
}

bool fieldEnabled(WidgetTester tester, String key) {
  return tester.widget<TextField>(find.byKey(ValueKey(key))).enabled ?? false;
}

FontStyle? fieldFont(WidgetTester tester, String key) {
  return tester.widget<TextField>(find.byKey(ValueKey(key))).style?.fontStyle;
}

class _AirportPlans extends PlanProvider {
  String? code;
  String? placeId;

  @override
  Future<PlaceSearchResult> searchPlaces({
    required String query,
    required String? token,
  }) async {
    return const PlaceSearchResult(
      status: 200,
      places: [
        PlaceSuggestion(placeId: 'place-jfk', name: 'JFK Airport'),
      ],
    );
  }

  @override
  Future<AirportPlaceWrite> saveAirportPlaceId({
    required String code,
    required String googlePlaceId,
    required String? token,
  }) async {
    this.code = code;
    placeId = googlePlaceId;
    return AirportPlaceWrite(
      status: 200,
      airport: Airport(
        code: code,
        name: 'John F Kennedy',
        city: 'New York',
        googlePlaceId: googlePlaceId,
      ),
    );
  }
}

void expectShownText(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final needed = paragraph.getMaxIntrinsicWidth(double.infinity);
  expect(paragraph.didExceedMaxLines, isFalse);
  expect(paragraph.size.width + 0.5, greaterThanOrEqualTo(needed));
}

void expectFullLabel(WidgetTester tester, String label) {
  final matches = find.text(label);
  expect(matches, findsWidgets);
  for (final element in matches.evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final needed = paragraph.getMaxIntrinsicWidth(double.infinity);
    expect(paragraph.didExceedMaxLines, isFalse, reason: label);
    expect(paragraph.size.width + 0.5, greaterThanOrEqualTo(needed), reason: label);
  }
}

void expectRowBottoms(WidgetTester tester, List<Finder> finders) {
  final first = tester.getBottomLeft(finders.first).dy;
  for (final finder in finders.skip(1)) {
    expect((tester.getBottomLeft(finder).dy - first).abs(), lessThan(2));
  }
}

Finder labeledFields(String label) {
  return find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );
}

String labeledText(WidgetTester tester, String label, int index) {
  return tester.widget<TextField>(labeledFields(label).at(index)).controller!.text;
}

Future<void> enterField(WidgetTester tester, String key, String value) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.enterText(finder, value);
  await tester.pump();
}

Future<void> enterLabeled(
  WidgetTester tester,
  String label,
  int index,
  String value,
) async {
  final finder = labeledFields(label).at(index);
  await tester.ensureVisible(finder);
  await tester.enterText(finder, value);
  await tester.pump();
}
