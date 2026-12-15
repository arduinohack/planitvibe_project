import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';
import 'package:planitvibe_frontend/utils/activity_type_icon.dart';

void main() {
  test('known types use their icons and unknown types use the event icon', () {
    expect(activityTypeIcon('flight'), Icons.flight);
    expect(activityTypeIcon('lodging'), Icons.hotel);
    expect(activityTypeIcon('hotel'), Icons.hotel);
    expect(activityTypeIcon('boating'), Icons.directions_boat);
    expect(activityTypeIcon('public_transport'), Icons.directions_bus);
    expect(activityTypeIcon('walking_or_cycling'), Icons.directions_walk);
    expect(activityTypeIcon('drive'), Icons.directions_car);
    expect(activityTypeIcon('car_service'), Icons.local_taxi);
    expect(activityTypeIcon('dining'), Icons.restaurant);
    expect(activityTypeIcon('tour'), Icons.attractions);
    expect(activityTypeIcon('ceremony'), Icons.celebration);
    expect(activityTypeIcon('shuttle'), Icons.airport_shuttle);
    expect(activityTypeIcon('balloon'), Icons.event);
  });

  testWidgets('the type icon sits between the drag handle and the name', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReorderableListView(
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            onReorderItem: (oldIndex, newIndex) {},
            children: [
              ItineraryActivityHeading(
                key: const ValueKey('flight'),
                dragIndex: 0,
                narrow: false,
                name: 'Outbound',
                icon: activityTypeIcon('flight'),
                iconTooltip: 'Flight',
              ),
              ItineraryActivityHeading(
                key: const ValueKey('stay'),
                dragIndex: 1,
                narrow: false,
                name: 'Inn',
                icon: activityTypeIcon('lodging'),
                iconTooltip: 'Hotel/Lodging',
              ),
              ItineraryActivityHeading(
                key: const ValueKey('linked'),
                dragIndex: null,
                narrow: false,
                name: 'Linked tour',
                icon: activityTypeIcon('tour'),
                iconTooltip: 'Tour',
              ),
            ],
          ),
        ),
      ),
    );

    void expectBetween(String name, IconData icon) {
      final heading = find.widgetWithText(ItineraryActivityHeading, name);
      final handle = tester.getCenter(
        find.descendant(of: heading, matching: find.byIcon(Icons.drag_handle)),
      );
      final mark = tester.getCenter(
        find.descendant(of: heading, matching: find.byIcon(icon)),
      );
      final title = tester.getCenter(find.text(name));
      expect(handle.dx, lessThan(mark.dx));
      expect(mark.dx, lessThan(title.dx));
    }

    expectBetween('Outbound', Icons.flight);
    expectBetween('Inn', Icons.hotel);

    final linked = find.widgetWithText(ItineraryActivityHeading, 'Linked tour');
    expect(
      find.descendant(of: linked, matching: find.byIcon(Icons.drag_handle)),
      findsNothing,
    );
    final tourIcon = tester.getCenter(
      find.descendant(of: linked, matching: find.byIcon(Icons.attractions)),
    );
    final tourName = tester.getCenter(find.text('Linked tour'));
    expect(tourIcon.dx, lessThan(tourName.dx));
  });
}
