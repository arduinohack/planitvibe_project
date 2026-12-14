import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  test('activity form groups stay in order', () {
    expect(activityFormGroupOrder, [
      'Identity',
      'Timing',
      'Place',
      'Logistics',
      'Links',
      'Notes',
      'Other',
    ]);
  });

  testWidgets('groups keep that order and an empty group is hidden', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: activityFormSections([
              for (final label in activityFormGroupOrder)
                ActivityFormSection(
                  label: label,
                  children: label == 'Place'
                      ? const <Widget>[]
                      : [Text('$label field')],
                ),
            ]),
          ),
        ),
      ),
    );

    expect(find.text('Place'), findsNothing);
    var lastDy = -1.0;
    for (final label in activityFormGroupOrder) {
      if (label == 'Place') continue;
      final dy = tester.getTopLeft(find.text(label)).dy;
      expect(dy, greaterThan(lastDy));
      lastDy = dy;
      expect(find.text('$label field'), findsOneWidget);
    }
  });

  testWidgets('wide layout places paired fields side by side', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ActivityFormPair(
            first: Text('Start time'),
            second: Text('End time'),
          ),
        ),
      ),
    );

    final start = tester.getTopLeft(find.text('Start time'));
    final end = tester.getTopLeft(find.text('End time'));
    expect(end.dx, greaterThan(start.dx + 20));
    expect((end.dy - start.dy).abs(), lessThan(1));
  });

  Widget formCell(String name) {
    return SizedBox(
      key: Key(name),
      height: 24,
      width: double.infinity,
      child: Text(name),
    );
  }

  testWidgets('a wide group lays controls in two columns', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityFormGroup(
            label: 'Logistics',
            children: [
              formCell('Booking reference'),
              formCell('Service provider'),
              ActivityFormSpan(child: formCell('Duration')),
              formCell('Gate'),
              formCell('Baggage claim'),
            ],
          ),
        ),
      ),
    );

    final booking = tester.getRect(find.byKey(const Key('Booking reference')));
    final provider = tester.getRect(find.byKey(const Key('Service provider')));
    final duration = tester.getRect(find.byKey(const Key('Duration')));
    final gate = tester.getRect(find.byKey(const Key('Gate')));
    final baggage = tester.getRect(find.byKey(const Key('Baggage claim')));

    expect(provider.left, greaterThan(booking.right));
    expect((provider.top - booking.top).abs(), lessThan(1));
    expect(duration.top, greaterThanOrEqualTo(booking.bottom));
    expect(duration.width, greaterThan(booking.width * 1.5));
    expect(gate.top, greaterThanOrEqualTo(duration.bottom));
    expect(gate.top, greaterThan(duration.top));
    expect(baggage.left, greaterThan(gate.right));
    expect((baggage.top - gate.top).abs(), lessThan(1));
    expect(find.text('Logistics'), findsOneWidget);
  });

  testWidgets('a narrow group keeps one column', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ActivityFormGroup(
            label: 'Identity',
            children: [
              formCell('Name'),
              formCell('Activity Type'),
              formCell('Room name'),
            ],
          ),
        ),
      ),
    );

    final name = tester.getTopLeft(find.text('Name'));
    final type = tester.getTopLeft(find.text('Activity Type'));
    final room = tester.getTopLeft(find.text('Room name'));
    expect(type.dy, greaterThan(name.dy + 8));
    expect(room.dy, greaterThan(type.dy + 8));
    expect((type.dx - name.dx).abs(), lessThan(1));
    expect((room.dx - name.dx).abs(), lessThan(1));
  });

  testWidgets('narrow layout stacks paired fields', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ActivityFormPair(
            first: Text('Booking reference'),
            second: Text('Service provider'),
          ),
        ),
      ),
    );

    final first = tester.getTopLeft(find.text('Booking reference'));
    final second = tester.getTopLeft(find.text('Service provider'));
    expect(second.dy, greaterThan(first.dy + 8));
    expect((second.dx - first.dx).abs(), lessThan(1));
  });

  testWidgets('Search Places starts with the Location text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);

    const placeId = 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8';
    String? searched;
    PlaceSearchPick? picked;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                picked = await showDialog<PlaceSearchPick>(
                  context: context,
                  builder: (context) => PlaceSearchDialog(
                    openingQuery: placeSearchOpeningQuery(' Harbor lunch '),
                    onSearch: (query) async {
                      searched = query;
                      return const PlaceSearchResult(
                        status: 200,
                        places: [
                          PlaceSuggestion(
                            placeId: placeId,
                            name: 'Cafe Paris',
                            address: 'Paris, France',
                          ),
                        ],
                      );
                    },
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Harbor lunch');
    expect(searched, 'Harbor lunch');
    expect(find.text('Cafe Paris, Paris, France'), findsOneWidget);
    expect(find.text(placeId), findsNothing);

    await tester.tap(find.text('Cafe Paris, Paris, France'));
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.place.name, 'Cafe Paris');
    expect(picked!.query, 'Harbor lunch');
    expect(picked!.place.placeId, placeId);
  });

  testWidgets('the selected place shows the Google name and Clear removes it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);

    const placeId = 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8';
    var cleared = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectedPlaceLine(
            placeName: 'Cafe Paris',
            placeId: placeId,
            onSearch: () {},
            onClear: () => cleared = true,
          ),
        ),
      ),
    );

    expect(find.text('Cafe Paris'), findsOneWidget);
    expect(find.text(placeId), findsNothing);
    expect(find.text('Search Places'), findsOneWidget);

    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(cleared, isTrue);
  });

  testWidgets('a stored place without a name does not show the Place ID', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);

    const placeId = 'ChIJISz8NjyuEmsRFTQ9Iw7Ear8';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SelectedPlaceLine(
            placeName: '',
            placeId: placeId,
          ),
        ),
      ),
    );

    expect(find.text('Selected place'), findsOneWidget);
    expect(find.text(placeId), findsNothing);
    expect(find.text('Search Places'), findsOneWidget);
    final clear = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Clear'),
    );
    final search = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Search Places'),
    );
    expect(clear.onPressed, isNull);
    expect(search.onPressed, isNull);
  });
}
