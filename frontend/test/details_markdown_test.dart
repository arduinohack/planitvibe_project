import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/details_markdown.dart';

void main() {
  test('details stay plain until lists are turned on', () {
    expect(detailsForDisplay('Bring a coat', richText: false), 'Bring a coat');
    expect(detailsForDisplay('Bring a coat', richText: true), 'Bring a coat');
    expect(
      detailsForDisplay('- Bring a coat\n- Hat', richText: false),
      '- Bring a coat\n- Hat',
    );
    expect(
      detailsForDisplay('- Bring a coat\n- Hat', richText: true),
      '• Bring a coat\n• Hat',
    );
    expect(
      detailsForDisplay('1. Gate\n2. Seat\nThanks', richText: true),
      '1. Gate\n2. Seat\nThanks',
    );
    expect(detailsForDisplay('  ', richText: true), '');
    expect(detailsHasListMarkers('Meet at 1. the gate'), isFalse);
    expect(detailsHasListMarkers('- Pack'), isTrue);
  });

  test('list buttons add and remove markers without dropping the words', () {
    final controller = TextEditingController(text: 'Pack\nTickets');
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    applyDetailsList(controller, numbered: false);
    expect(controller.text, '- Pack\n- Tickets');

    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    applyDetailsList(controller, numbered: true);
    expect(controller.text, '1. Pack\n2. Tickets');

    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    applyDetailsList(controller, numbered: true);
    expect(controller.text, 'Pack\nTickets');

    final oneLine = TextEditingController(text: 'Keep\nChange');
    oneLine.selection = TextSelection.collapsed(offset: oneLine.text.length);
    applyDetailsList(oneLine, numbered: false);
    expect(oneLine.text, 'Keep\n- Change');

    final empty = TextEditingController();
    applyDetailsList(empty, numbered: false);
    expect(empty.text, '- ');
  });

  testWidgets('the card renders lists and the plain view keeps the markers', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DetailsCardLine(
            text: '- Pack\n1. Tickets',
            richText: true,
          ),
        ),
      ),
    );

    expect(find.text('Details:'), findsOneWidget);
    expect(find.text('•'), findsOneWidget);
    expect(find.text('Pack'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
    expect(find.text('Tickets'), findsOneWidget);
    expect(find.text('• List'), findsNothing);
    expect(find.text('1. List'), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DetailsCardLine(
            text: '- Pack',
            richText: false,
          ),
        ),
      ),
    );
    expect(find.textContaining('- Pack'), findsOneWidget);
    expect(find.text('•'), findsNothing);
  });

  testWidgets('the toolbar writes a bullet and then a number', (tester) async {
    final controller = TextEditingController(text: 'Pack');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DetailsListToolbar(controller: controller)),
      ),
    );

    await tester.tap(find.text('• List'));
    await tester.pump();
    expect(controller.text, '- Pack');

    await tester.tap(find.text('1. List'));
    await tester.pump();
    expect(controller.text, '1. Pack');
  });
}
