import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/utils/flight_path.dart';
import 'package:planitvibe_frontend/utils/plan_pdf.dart';
import 'package:planitvibe_frontend/widgets/flight_path_map.dart';

Activity _activity({
  ActivityType type = ActivityType.flight,
  String typeLabel = '',
  List<FlightLeg> legs = const [],
  String? origin,
  String? destination,
  String originGooglePlaceId = '',
  String destinationGooglePlaceId = '',
  String id = 'flight-1',
}) {
  return Activity(
    id: id,
    planId: 'plan',
    name: 'DL2063',
    type: type,
    typeLabel: typeLabel,
    origin: origin,
    destination: destination,
    originGooglePlaceId: originGooglePlaceId,
    destinationGooglePlaceId: destinationGooglePlaceId,
    legs: legs,
  );
}

PlanPdfRow _row({
  Uint8List? mapImage,
  String googlePlaceId = '',
  String mapKey = '',
  String mapCaption = '',
}) {
  return PlanPdfRow(
    dayHeader: 'Day 1',
    type: 'Flight',
    name: 'DL2063',
    start: '',
    end: '',
    duration: '',
    location: '',
    details: '',
    bookingReference: '',
    cost: '',
    gate: '',
    baggageClaim: '',
    roomNumber: '',
    serviceProvider: '',
    googlePlaceId: googlePlaceId,
    mapImage: mapImage,
    mapKey: mapKey,
    mapCaption: mapCaption,
  );
}

void main() {
  test('boating uses two place ids and omits a partial pair', () {
    final stops = boatingPathStops(
      _activity(
        type: ActivityType.boating,
        typeLabel: 'boating',
        origin: 'Miami',
        destination: 'Nassau',
        originGooglePlaceId: 'place-miami',
        destinationGooglePlaceId: 'place-nassau',
      ),
    );
    expect(stops.map((stop) => stop.token), ['place:place-miami', 'place:place-nassau']);
    expect(flightPathCaption(stops), 'Miami – Nassau');
    expect(
      boatingPathStops(
        _activity(type: ActivityType.boating, typeLabel: 'boating', origin: 'Miami'),
      ),
      isEmpty,
    );
    expect(
      boatingPathStops(
        _activity(
          type: ActivityType.flight,
          origin: 'Miami',
          destination: 'Nassau',
        ),
      ),
      isEmpty,
    );
  });

  test('ferry and train_ferry do not get a geodesic place pair', () {
    expect(
      placePairPathStops(
        _activity(
          type: ActivityType.ferry,
          typeLabel: 'ferry',
          origin: 'Pier 52',
          destination: 'Island',
          originGooglePlaceId: 'place-pier',
          destinationGooglePlaceId: 'place-island',
        ),
      ),
      isEmpty,
    );
    expect(
      placePairPathStops(
        _activity(
          type: ActivityType.train_ferry,
          typeLabel: 'train_ferry',
          originGooglePlaceId: 'place-pier',
          destinationGooglePlaceId: 'place-island',
        ),
      ),
      isEmpty,
    );
    final boating = placePairPathStops(
      _activity(
        type: ActivityType.boating,
        typeLabel: 'boating',
        origin: 'Miami',
        destination: 'Nassau',
        originGooglePlaceId: 'place-miami',
        destinationGooglePlaceId: 'place-nassau',
      ),
    );
    expect(boating.map((stop) => stop.token), [
      'place:place-miami',
      'place:place-nassau',
    ]);
  });

  test('a one-leg flight is origin then destination', () {
    final stops = flightPathStops(
      _activity(
        legs: const [
          FlightLeg(originCode: 'atl', destinationCode: 'DEN'),
        ],
      ),
    );
    expect(stops.map((stop) => stop.token), ['ATL', 'DEN']);
    expect(flightPathCaption(stops), 'ATL – DEN');
  });

  test('a connection keeps the shared airport once', () {
    final stops = flightPathStops(
      _activity(
        legs: const [
          FlightLeg(originCode: 'ATL', destinationCode: 'DEN'),
          FlightLeg(originCode: 'DEN', destinationCode: 'SEA'),
        ],
      ),
    );
    expect(stops.map((stop) => stop.token), ['ATL', 'DEN', 'SEA']);
  });

  test('a round trip keeps the return airport on the path', () {
    final stops = flightPathStops(
      _activity(
        legs: const [
          FlightLeg(originCode: 'ATL', destinationCode: 'DEN'),
          FlightLeg(originCode: 'DEN', destinationCode: 'ATL'),
        ],
      ),
    );
    expect(stops.map((stop) => stop.token), ['ATL', 'DEN', 'ATL']);
  });

  test('an open jaw keeps the new origin', () {
    final stops = flightPathStops(
      _activity(
        legs: const [
          FlightLeg(originCode: 'ATL', destinationCode: 'DEN'),
          FlightLeg(originCode: 'LAX', destinationCode: 'SEA'),
        ],
      ),
    );
    expect(stops.map((stop) => stop.token), ['ATL', 'DEN', 'LAX', 'SEA']);
  });

  test('dining and train_ferry do not get a flight path', () {
    expect(
      flightPathStops(_activity(type: ActivityType.dining)),
      isEmpty,
    );
    expect(
      flightPathStops(_activity(type: ActivityType.train_ferry)),
      isEmpty,
    );
  });

  test('without legs, a name pair is still two stops', () {
    final stops = flightPathStops(
      _activity(origin: 'Atlanta', destination: 'Denver'),
    );
    expect(stops.map((stop) => stop.token), ['Atlanta', 'Denver']);
  });

  test('place maps still collapse and each flight map is kept', () {
    final png = Uint8List.fromList([1, 2, 3]);
    final place = mapsToPrint([
      _row(mapImage: png, googlePlaceId: 'place-1'),
      _row(mapImage: png, googlePlaceId: 'place-1'),
    ]);
    expect(place, hasLength(1));

    final flights = mapsToPrint([
      _row(mapImage: png, googlePlaceId: 'place-1', mapKey: 'flight:a'),
      _row(
        mapImage: png,
        googlePlaceId: 'place-1',
        mapKey: 'flight:b',
        mapCaption: 'ATL – SEA',
      ),
    ]);
    expect(flights, hasLength(2));
    expect(flights.last.mapCaption, 'ATL – SEA');
  });

  testWidgets('the card shows the path image and the airport codes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    var loads = 0;
    final stops = flightPathStops(
      _activity(
        legs: const [
          FlightLeg(originCode: 'ATL', destinationCode: 'DEN'),
          FlightLeg(originCode: 'DEN', destinationCode: 'SEA'),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlightPathMap(
            planId: 'plan',
            stops: stops,
            cache: FlightPathMapCache(),
            load: (_) async {
              loads += 1;
              return PlanPlaceMapResult(status: 200, bytes: Uint8List.fromList(png));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(loads, 1);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('ATL – DEN – SEA'), findsOneWidget);
  });

  testWidgets('a failed map load is omitted', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    final stops = flightPathStops(
      _activity(
        legs: const [
          FlightLeg(originCode: 'ATL', destinationCode: 'DEN'),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlightPathMap(
            planId: 'plan',
            stops: stops,
            cache: FlightPathMapCache(),
            load: (_) async => const PlanPlaceMapResult(status: 503),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
    expect(find.text('ATL – DEN'), findsNothing);
  });

  testWidgets('a failed boating map says it could not load', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    final stops = boatingPathStops(
      _activity(
        type: ActivityType.boating,
        typeLabel: 'boating',
        origin: 'Miami',
        destination: 'Nassau',
        originGooglePlaceId: 'place-miami',
        destinationGooglePlaceId: 'place-nassau',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FlightPathMap(
            planId: 'plan',
            stops: stops,
            cache: FlightPathMapCache(),
            unavailableMessage: 'Could not load the map.',
            load: (_) async => const PlanPlaceMapResult(status: 503),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
    expect(find.text('Could not load the map.'), findsOneWidget);
  });
}
