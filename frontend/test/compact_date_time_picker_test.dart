import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/widgets/compact_date_time_picker.dart';

Future<void> _setSurface(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('a wide window shows the calendar and clock side by side', (
    tester,
  ) async {
    await _setSurface(tester, const Size(1280, 900));
    DateTime? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                picked = await showCompactDateTimeDialog(
                  context: context,
                  title: 'Start',
                  initial: DateTime(2026, 10, 10, 15, 30),
                  subtitle: (_) => 'PDT',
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

    expect(tester.takeException(), isNull);
    expect(find.text('PDT'), findsOneWidget);
    expect(find.text('AM'), findsOneWidget);
    expect(find.text('PM'), findsOneWidget);
    final calendar = tester.getTopLeft(find.byType(CalendarDatePicker));
    final period = tester.getTopLeft(find.text('PM'));
    expect(period.dx, greaterThan(calendar.dx + 200));
    expect((period.dy - calendar.dy).abs(), lessThan(120));

    await tester.tap(find.text('AM'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('compact-calendar')),
        matching: find.text('12'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.year, 2026);
    expect(picked!.month, 10);
    expect(picked!.day, 12);
    expect(picked!.hour, 3);
    expect(picked!.minute, 30);
  });

  testWidgets('a narrow window stacks the calendar above the clock', (
    tester,
  ) async {
    await _setSurface(tester, const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                showCompactDateTimeDialog(
                  context: context,
                  title: 'End',
                  initial: DateTime(2026, 10, 10, 9, 5),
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

    expect(tester.takeException(), isNull);
    final calendar = tester.getTopLeft(find.byType(CalendarDatePicker));
    final period = tester.getTopLeft(find.text('AM'));
    expect(period.dy, greaterThan(calendar.dy + 200));
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('the clock face sets the hour and keeps AM or PM', (
    tester,
  ) async {
    await _setSurface(tester, const Size(800, 900));
    int? hour;
    int? minute;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CompactDateTimePicker(
            date: DateTime(2026, 10, 10),
            hour: 15,
            minute: 30,
            onDate: (_) {},
            onHour: (value) => hour = value,
            onMinute: (value) => minute = value,
          ),
        ),
      ),
    );

    final dial = tester.getCenter(find.byKey(const Key('clock-dial')));
    await tester.tapAt(dial + const Offset(0, 70));
    await tester.pump();
    expect(hour, 18);

    await tester.tap(find.byKey(const Key('clock-minute')));
    await tester.pump();
    await tester.tapAt(dial + const Offset(70, 0));
    await tester.pump();
    expect(minute, 15);
  });
}
