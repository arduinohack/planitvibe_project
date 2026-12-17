/// Event plans are stored as type `plan`. Trips stay `trip`.
bool isEventPlan(String? type) => type?.trim().toLowerCase() == 'plan';

/// Stored type. An event plan is `plan`. Everything else is a trip.
String canonicalPlanType(String? type) => isEventPlan(type) ? 'plan' : 'trip';

/// Trip or Event, for the choice and the plan summary.
String planKindLabel(String? type) => isEventPlan(type) ? 'Event' : 'Trip';

/// Place field. Events say Location. Trips say Destination.
String planPlaceLabel(String? type) =>
    isEventPlan(type) ? 'Location' : 'Destination';

/// The one place string. Events prefer location. Trips prefer destination.
/// The other field fills a blank.
String storedPlanPlace(String? type, String? destination, String? location) {
  final dest = destination?.trim() ?? '';
  final loc = location?.trim() ?? '';
  if (isEventPlan(type)) return loc.isNotEmpty ? loc : dest;
  return dest.isNotEmpty ? dest : loc;
}

/// Noun used in headers and the room filter. Blank becomes "Room".
String displayRoomLabel(String? label) {
  final text = label?.trim() ?? '';
  return text.isEmpty ? 'Room' : text;
}

/// Stored breakout name. Blank becomes unset.
String? storedRoomName(String? name) {
  final text = name?.trim() ?? '';
  return text.isEmpty ? null : text;
}

/// `Hall A`, or `Unassigned` when the activity has no room.
/// A name that already starts with the label is not repeated.
String eventRoomTitle({
  required String roomLabel,
  required String? roomName,
}) {
  final name = storedRoomName(roomName);
  if (name == null) return 'Unassigned';
  final label = displayRoomLabel(roomLabel);
  if (name.toLowerCase().startsWith(label.toLowerCase())) return name;
  return '$label $name';
}

/// `Day 1 · Hall A`. An unset name is `Day 1 · Unassigned`.
String eventRoomHeader({
  required int dayNumber,
  required String roomLabel,
  required String? roomName,
}) {
  return 'Day $dayNumber · ${eventRoomTitle(roomLabel: roomLabel, roomName: roomName)}';
}

class EventRoomGroup {
  final String? roomName;
  final String header;
  final String title;
  final List<int> indexes;

  const EventRoomGroup({
    required this.roomName,
    required this.header,
    required this.title,
    required this.indexes,
  });
}

int _roomOrder(String left, String right) {
  final byFold = left.toLowerCase().compareTo(right.toLowerCase());
  if (byFold != 0) return byFold;
  return left.compareTo(right);
}

/// Named rooms in alphabetical order, then activities with no room name.
/// Indexes inside a room stay in the order they were given.
List<EventRoomGroup> eventRoomGroups({
  required int dayNumber,
  required String roomLabel,
  required List<int> indexes,
  required List<String?> roomNames,
}) {
  final named = <String, List<int>>{};
  final unassigned = <int>[];
  for (final index in indexes) {
    if (index < 0 || index >= roomNames.length) continue;
    final name = storedRoomName(roomNames[index]);
    if (name == null) {
      unassigned.add(index);
      continue;
    }
    named.putIfAbsent(name, () => <int>[]).add(index);
  }
  final keys = named.keys.toList()..sort(_roomOrder);
  EventRoomGroup groupFor(String? name, List<int> groupIndexes) {
    final title = eventRoomTitle(roomLabel: roomLabel, roomName: name);
    return EventRoomGroup(
      roomName: name,
      title: title,
      header: 'Day $dayNumber · $title',
      indexes: groupIndexes,
    );
  }

  return [
    for (final name in keys) groupFor(name, named[name]!),
    if (unassigned.isNotEmpty) groupFor(null, unassigned),
  ];
}

/// Distinct stored room names, alphabetical. Blank names are left out.
List<String> eventRoomChoices(List<String?> names) {
  final unique = <String>{};
  for (final name in names) {
    final stored = storedRoomName(name);
    if (stored != null) unique.add(stored);
  }
  final list = unique.toList()..sort(_roomOrder);
  return list;
}
