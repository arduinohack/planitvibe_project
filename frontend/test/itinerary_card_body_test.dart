import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

Future<void> _setSurface(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 600);
  addTearDown(tester.view.reset);
}

void main() {
  test('a guest or a linked activity opens the form read-only', () {
    expect(
      activityFormIsReadOnly(canChange: false, linked: false),
      isTrue,
    );
    expect(activityFormIsReadOnly(canChange: true, linked: true), isTrue);
    expect(activityFormIsReadOnly(canChange: true, linked: false), isFalse);
  });

  testWidgets('an owner tap on the card body opens edit', (tester) async {
    await _setSurface(tester);
    var edits = 0;
    await tester.pumpWidget(
      _card(
        onEdit: () => edits++,
        child: const Text('Museum'),
      ),
    );

    await tester.tap(find.text('Museum'));
    await tester.pump();

    expect(edits, 1);
    expect(find.byIcon(Icons.edit), findsNothing);
  });

  testWidgets('a guest tap on the card body does not open edit', (tester) async {
    await _setSurface(tester);
    var edits = 0;
    await tester.pumpWidget(
      _card(
        onEdit: null,
        child: const Text('Museum'),
      ),
    );

    await tester.tap(find.text('Museum'));
    await tester.pump();

    expect(edits, 0);
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('directions, warning, and reaction taps stay on those controls', (
    tester,
  ) async {
    await _setSurface(tester);
    var edits = 0;
    var directions = 0;
    var warnings = 0;
    var votes = 0;
    await tester.pumpWidget(
      _card(
        onEdit: () => edits++,
        child: Column(
          children: [
            const Text('Museum'),
            IconButton(
              tooltip: 'Directions',
              onPressed: () => directions++,
              icon: const Icon(Icons.map),
            ),
            IconButton(
              tooltip: 'History',
              onPressed: () {},
              icon: const Icon(Icons.history),
            ),
            InkWell(
              onTap: () => warnings++,
              child: const Text('Tight travel (~40 min)'),
            ),
            TextButton(
              onPressed: () => votes++,
              child: const Text('Thumbs up'),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.byTooltip('Directions'));
    await tester.tap(find.byTooltip('History'));
    await tester.tap(find.text('Tight travel (~40 min)'));
    await tester.tap(find.text('Thumbs up'));
    await tester.pump();

    expect(directions, 1);
    expect(warnings, 1);
    expect(votes, 1);
    expect(edits, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a drag handle tap does not open edit', (tester) async {
    await _setSurface(tester);
    var edits = 0;
    var moves = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReorderableListView(
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            onReorderItem: (oldIndex, newIndex) => moves++,
            children: [
              Card(
                key: const ValueKey('museum'),
                child: ItineraryCardBody(
                  onEdit: () => edits++,
                  child: const Row(
                    children: [
                      ItineraryDragHandle(index: 0),
                      Text('Museum'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.drag_handle));
    await tester.pump();

    expect(edits, 0);
    expect(moves, 0);
    expect(tester.takeException(), isNull);
  });
}

Widget _card({required VoidCallback? onEdit, required Widget child}) {
  return MaterialApp(
    home: Scaffold(
      body: Card(
        child: ItineraryCardBody(onEdit: onEdit, child: child),
      ),
    ),
  );
}
