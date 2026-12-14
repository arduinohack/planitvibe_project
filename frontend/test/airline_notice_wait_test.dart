import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/config/constants.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  test('the wait limit matches the 90 second extraction timeout', () {
    expect(airlineNoticeExtractTimeoutSeconds, 90);
    expect(airlineNoticeWaitLabel(12), 'Reading notice… 12s / 90s');
  });

  testWidgets('the wait counter advances every second and stays up', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (context) => const AirlineNoticeWaitDialog(),
              );
            },
            child: const Text('Find updates'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Find updates'));
    await tester.pump();
    expect(find.text('Reading notice… 0s / 90s'), findsOneWidget);

    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    expect(find.text('Reading notice… 0s / 90s'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Reading notice… 1s / 90s'), findsOneWidget);

    await tester.pump(const Duration(seconds: 11));
    expect(find.text('Reading notice… 12s / 90s'), findsOneWidget);

    Navigator.of(
      tester.element(find.text('Reading notice… 12s / 90s')),
    ).pop();
    await tester.pumpAndSettle();
    expect(find.text('Reading notice… 12s / 90s'), findsNothing);
  });
}
