import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  testWidgets('a room header sits below and to the right of the day', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Day 3 · Thu 17-Dec',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              ItineraryRoomHeader(label: 'Room A'),
            ],
          ),
        ),
      ),
    );

    final day = tester.getTopLeft(find.text('Day 3 · Thu 17-Dec'));
    final room = tester.getTopLeft(find.text('Room A'));
    expect(room.dy, greaterThan(day.dy));
    expect(room.dx, greaterThan(day.dx + 8));
  });
}
