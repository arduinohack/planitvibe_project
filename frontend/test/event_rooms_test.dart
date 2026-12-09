import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/event_rooms.dart';

void main() {
  test('event plans are type plan', () {
    expect(isEventPlan('plan'), isTrue);
    expect(isEventPlan(' Plan '), isTrue);
    expect(isEventPlan('trip'), isFalse);
    expect(isEventPlan(null), isFalse);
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
    expect(groups.map((group) => group.roomName).toList(), [
      'A',
      'B',
      'Hall A',
      null,
    ]);
    expect(groups[1].indexes, [0, 5]);
    expect(groups.last.indexes, [2, 3]);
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
    expect(
      eventRoomChoices(['Hall B', '  ', null, 'hall a', 'Hall B', 'A']),
      ['A', 'hall a', 'Hall B'],
    );
  });
}
