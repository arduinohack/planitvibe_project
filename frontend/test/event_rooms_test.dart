import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/event_rooms.dart';

void main() {
  test('event plans are type plan', () {
    expect(isEventPlan('plan'), isTrue);
    expect(isEventPlan(' Plan '), isTrue);
    expect(isEventPlan('trip'), isFalse);
    expect(isEventPlan(null), isFalse);
  });

  test('the place label and stored place follow the plan type', () {
    expect(planKindLabel('trip'), 'Trip');
    expect(planKindLabel('plan'), 'Event');
    expect(planKindLabel(' Plan '), 'Event');
    expect(planKindLabel(null), 'Trip');
    expect(planPlaceLabel('trip'), 'Destination');
    expect(planPlaceLabel('plan'), 'Location');
    expect(canonicalPlanType(' Plan '), 'plan');
    expect(canonicalPlanType('event'), 'trip');
    expect(storedPlanPlace('trip', 'Paris', 'Hall'), 'Paris');
    expect(storedPlanPlace('trip', '  ', 'Hall'), 'Hall');
    expect(storedPlanPlace('plan', 'Paris', 'Hall'), 'Hall');
    expect(storedPlanPlace('plan', 'Paris', ' '), 'Paris');
  });

  test('room sections are alphabetical and unassigned is last', () {
    final groups = eventRoomGroups(
      dayNumber: 1,
      roomLabel: 'Hall',
      indexes: [0, 1, 2, 3, 4, 5],
      roomNames: ['B', 'A', null, '  ', 'Hall A', 'B'],
    );

    expect(groups.map((group) => group.header).toList(), [
      'Day 1 · Hall A',
      'Day 1 · Hall B',
      'Day 1 · Hall A',
      'Day 1 · Unassigned',
    ]);
    expect(groups.map((group) => group.title).toList(), [
      'Hall A',
      'Hall B',
      'Hall A',
      'Unassigned',
    ]);
    expect(groups.map((group) => group.roomName).toList(), [
      'A',
      'B',
      'Hall A',
      null,
    ]);
    expect(groups[1].indexes, [0, 5]);
    expect(groups.last.indexes, [2, 3]);
  });

  test('a room title omits the day and unassigned is the blank name', () {
    expect(
      eventRoomTitle(roomLabel: 'Room', roomName: 'A'),
      'Room A',
    );
    expect(
      eventRoomTitle(roomLabel: 'Room', roomName: null),
      'Unassigned',
    );
    final groups = eventRoomGroups(
      dayNumber: 3,
      roomLabel: 'Room',
      indexes: [0, 1],
      roomNames: ['B', 'A'],
    );
    expect(groups.map((group) => group.title).toList(), ['Room A', 'Room B']);
    expect(groups.any((group) => group.title == 'Unassigned'), isFalse);
  });

  test('a name that already starts with the label is not repeated', () {
    expect(
      eventRoomHeader(dayNumber: 2, roomLabel: 'Bridge', roomName: 'Bridge 2'),
      'Day 2 · Bridge 2',
    );
    expect(
      eventRoomHeader(dayNumber: 2, roomLabel: '  ', roomName: 'Main'),
      'Day 2 · Room Main',
    );
  });

  test('room choices are the stored names in alphabetical order', () {
    expect(eventRoomChoices(['Hall B', '  ', null, 'hall a', 'Hall B', 'A']), [
      'A',
      'hall a',
      'Hall B',
    ]);
  });
}
