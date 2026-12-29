import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';
import 'package:planitvibe_frontend/utils/activity_type_icon.dart';

void main() {
  test('known types use their icons and unknown types use the event icon', () {
    expect(activityTypeIcon('flight'), Icons.flight);
    expect(activityTypeIcon('lodging'), Icons.hotel);
    expect(activityTypeIcon('hotel'), Icons.hotel);
    expect(activityTypeIcon('boating'), Icons.sailing);
    expect(activityTypeIcon('ferry'), Icons.directions_ferry);
    expect(activityTypeIcon('cruise'), Icons.directions_boat);
    expect(activityTypeIcon('train'), Icons.train);
    expect(activityTypeIcon('train_ferry'), Icons.train);
    expect(activityTypeIcon('public_transport'), Icons.directions_bus);
    expect(activityTypeIcon('walking_or_cycling'), Icons.directions_walk);
    expect(activityTypeIcon('drive'), Icons.directions_car);
    expect(activityTypeIcon('car_service'), Icons.local_taxi);
    expect(activityTypeIcon('dining'), Icons.restaurant);
    expect(activityTypeIcon('tour'), Icons.hiking);
    expect(activityTypeIcon('activity'), Icons.local_activity);
    expect(activityTypeIcon('attraction'), Icons.museum);
    expect(activityTypeIcon('tour'), isNot(activityTypeIcon('activity')));
    expect(activityTypeIcon('activity'), isNot(activityTypeIcon('attraction')));
    expect(activityTypeIcon('tour'), isNot(activityTypeIcon('attraction')));
    expect(activityTypeIcon('ceremony'), Icons.celebration);
    expect(activityTypeIcon('shuttle'), Icons.airport_shuttle);
    expect(activityTypeIcon('balloon'), Icons.event);
  });

  testWidgets('the type icon sits between the drag handle and the name', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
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
              ItineraryActivityHeading(
                key: const ValueKey('activity'),
                dragIndex: 4,
                narrow: false,
                name: 'Museum visit',
                icon: activityTypeIcon('activity'),
                iconTooltip: 'Activity',
              ),
              ItineraryActivityHeading(
                key: const ValueKey('attraction'),
                dragIndex: 5,
                narrow: false,
                name: 'City museum',
                icon: activityTypeIcon('attraction'),
                iconTooltip: 'Attraction',
              ),
              ItineraryActivityHeading(
                key: const ValueKey('boat'),
                dragIndex: 2,
                narrow: false,
                name: 'Harbor sail',
                icon: activityTypeIcon('boating'),
                iconTooltip: 'Boating',
              ),
              ItineraryActivityHeading(
                key: const ValueKey('ferry'),
                dragIndex: 3,
                narrow: false,
                name: 'Island ferry',
                icon: activityTypeIcon('ferry'),
                iconTooltip: 'Ferry',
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
    expectBetween('Harbor sail', Icons.sailing);
    expectBetween('Island ferry', Icons.directions_ferry);
    expectBetween('Museum visit', Icons.local_activity);
    expectBetween('City museum', Icons.museum);
    expect(activityTypeIcon('boating'), isNot(activityTypeIcon('ferry')));

    final linked = find.widgetWithText(ItineraryActivityHeading, 'Linked tour');
    expect(
      find.descendant(of: linked, matching: find.byIcon(Icons.drag_handle)),
      findsNothing,
    );
    final tourIcon = tester.getCenter(
      find.descendant(of: linked, matching: find.byIcon(Icons.hiking)),
    );
    final tourName = tester.getCenter(find.text('Linked tour'));
    expect(tourIcon.dx, lessThan(tourName.dx));
    expect(
      tester.widget<Icon>(find.descendant(of: linked, matching: find.byIcon(Icons.hiking))).size,
      24,
    );
  });
}
