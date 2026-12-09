import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/widgets/plan_kind_fields.dart';

void main() {
  testWidgets('Trip is the default and the place label follows the choice', (
    tester,
  ) async {
    var type = 'trip';
    final place = TextEditingController();
    addTearDown(place.dispose);
    final room = TextEditingController(text: 'Room');
    addTearDown(room.dispose);

    Future<void> pumpFields() {
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return PlanKindFields(
                      type: type,
                      place: place,
                      roomLabel: room,
                      onChanged: (next) => setState(() => type = next),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
    }

    await pumpFields();
    expect(find.text('Trip'), findsOneWidget);
    expect(find.text('Event'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.text('Location'), findsNothing);
    expect(find.text('Room label'), findsNothing);
    expect(
      tester
          .widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>))
          .selected,
      {'trip'},
    );

    await tester.enterText(find.byType(TextField), 'Hall');
    await tester.tap(find.text('Event'));
    await tester.pump();
    expect(place.text, 'Hall');
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Destination'), findsNothing);
    expect(find.text('Room label'), findsOneWidget);
    expect(
      tester
          .widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>))
          .selected,
      {'plan'},
    );

    await tester.tap(find.text('Trip'));
    await tester.pump();
    expect(place.text, 'Hall');
    expect(find.text('Destination'), findsOneWidget);
    expect(find.text('Room label'), findsNothing);
  });

  testWidgets('an event plan starts on Event and Location', (tester) async {
    final place = TextEditingController(text: 'Hall');
    addTearDown(place.dispose);
    final room = TextEditingController(text: 'Hall');
    addTearDown(room.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanKindFields(
            type: 'plan',
            place: place,
            roomLabel: room,
            onChanged: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Room label'), findsOneWidget);
    expect(find.text('Hall'), findsWidgets);
    expect(
      tester
          .widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>))
          .selected,
      {'plan'},
    );
  });
}
