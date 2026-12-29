import '../models/user.dart'; // Add this line for User class in participants
import '../utils/activity_time.dart';
import '../utils/directions_window.dart';
import '../utils/event_rooms.dart';
import 'activity.dart';

String _twoDigitDatePart(int value) => value.toString().padLeft(2, '0');

String _ymd(int year, int month, int day) {
  return '${year.toString().padLeft(4, '0')}-${_twoDigitDatePart(month)}-${_twoDigitDatePart(day)}';
}

/// UTC calendar date from a plan field. Null stays "not set".
String formatPlanDate(DateTime? value) {
  if (value == null) return 'not set';
  final utc = value.toUtc();
  return _ymd(utc.year, utc.month, utc.day);
}

/// Calendar day of [instant] in [planTimeZone]. Empty zone uses [deviceTimeZone],
/// then the device local zone.
String formatPlanHeaderDate(
  DateTime instant, {
  String planTimeZone = '',
  String? deviceTimeZone,
}) {
  final plan = planTimeZone.trim();
  final zone = plan.isNotEmpty ? plan : (deviceTimeZone ?? '').trim();
  if (zone.isEmpty) {
    final local = instant.toLocal();
    return _ymd(local.year, local.month, local.day);
  }
  final clock = clockInZone(instant, zone);
  return _ymd(clock.year, clock.month, clock.day);
}

/// Date line from a precomputed activity span. Null when [earliestStart] is null.
/// Same calendar day in the plan zone is one date. Empty plan zone uses the device zone.
String? planSpanDateLine({
  DateTime? earliestStart,
  DateTime? latestEnd,
  String planTimeZone = '',
  String? deviceTimeZone,
}) {
  if (earliestStart == null) return null;
  final startLabel = formatPlanHeaderDate(
    earliestStart,
    planTimeZone: planTimeZone,
    deviceTimeZone: deviceTimeZone,
  );
  final endLabel = formatPlanHeaderDate(
    latestEnd ?? earliestStart,
    planTimeZone: planTimeZone,
    deviceTimeZone: deviceTimeZone,
  );
  if (startLabel == endLabel) return 'Dates: $startLabel';
  return 'Dates: $startLabel - $endLabel';
}

/// Plan detail header dates from activity times. Null when there is no line to show.
/// Earliest start and latest end; an activity with no end uses its start.
/// Same calendar day in the plan zone is one date. No activities, or none with a
/// start, hides the line. Empty plan zone uses the device zone.
String? planHeaderDateLine(
  List<Activity> activities, {
  String planTimeZone = '',
  String? deviceTimeZone,
}) {
  if (activities.isEmpty) return null;
  DateTime? earliestStart;
  DateTime? latestEnd;
  for (final activity in activities) {
    final start = activity.startTime;
    final end = activity.endTime ?? start;
    if (start != null &&
        (earliestStart == null || start.isBefore(earliestStart))) {
      earliestStart = start;
    }
    if (end != null && (latestEnd == null || end.isAfter(latestEnd))) {
      latestEnd = end;
    }
  }
  return planSpanDateLine(
    earliestStart: earliestStart,
    latestEnd: latestEnd,
    planTimeZone: planTimeZone,
    deviceTimeZone: deviceTimeZone,
  );
}

DateTime _ymdDate(String value) {
  return DateTime.utc(
    int.parse(value.substring(0, 4)),
    int.parse(value.substring(5, 7)),
    int.parse(value.substring(8, 10)),
  );
}

int _dayNumber(String dayKey, String origin) {
  return _ymdDate(dayKey).difference(_ymdDate(origin)).inDays + 1;
}

const _legCalendarTypes = <String>{
  'flight',
  'train',
  'trainferry',
  'train_ferry',
  'shuttle',
  'cruise',
};

String _calendarTypeKey(Activity activity) {
  final stored = activity.typeLabel.trim();
  final raw = stored.isNotEmpty ? stored : activity.type.name;
  return raw.toLowerCase().replaceAll('_', '');
}

/// Leg whose destination zone dates a flight, train, shuttle, or cruise.
/// The start sits on the latest departure at or before it. A start before
/// every dated departure uses the first leg. A start after every dated
/// departure uses the last leg. A missing start uses the last leg.
FlightLeg? _legForCalendarDay(Activity activity) {
  if (!_legCalendarTypes.contains(_calendarTypeKey(activity))) return null;
  final legs = activity.legs;
  if (legs.isEmpty) return null;
  final start = activity.startTime;
  if (start == null) return legs.last;
  final startUtc = start.toUtc();
  var chosen = -1;
  var dated = 0;
  var startIsAfterDated = true;
  for (var index = 0; index < legs.length; index++) {
    final departure = legs[index].departure;
    if (departure == null) continue;
    dated++;
    if (departure.toUtc().isAfter(startUtc)) {
      startIsAfterDated = false;
    } else {
      chosen = index;
    }
  }
  if (dated == 0 || chosen < 0) return legs.first;
  if (startIsAfterDated) return legs.last;
  return legs[chosen];
}

/// Time zone that chooses this activity's calendar day.
/// A place selected from search wins when both its id and [Activity.endTimeZone]
/// are set. A flight, train, shuttle, or cruise with legs uses the destination
/// zone of the leg that contains [Activity.startTime], or the last leg when
/// the start is after every leg. Otherwise [Activity.endTimeZone] is used.
/// A blank result is [planTimeZone].
String activityLocationTimeZone(Activity activity, String planTimeZone) {
  final endZone = activity.endTimeZone.trim();
  if (activity.googlePlaceId.trim().isNotEmpty && endZone.isNotEmpty) {
    return endZone;
  }
  final leg = _legForCalendarDay(activity);
  if (leg != null) {
    final zone = leg.destinationTimeZone.trim();
    if (zone.isNotEmpty) return zone;
  }
  if (endZone.isNotEmpty) return endZone;
  return planTimeZone;
}

String _itineraryZone(
  int index, {
  List<String>? locationTimeZones,
  required String planTimeZone,
}) {
  if (locationTimeZones != null &&
      index >= 0 &&
      index < locationTimeZones.length) {
    final zone = locationTimeZones[index].trim();
    if (zone.isNotEmpty) return zone;
  }
  return planTimeZone;
}

String? _itineraryDayKey(
  DateTime? instant,
  String zone, {
  String? deviceTimeZone,
}) {
  if (instant == null) return null;
  return formatPlanHeaderDate(
    instant,
    planTimeZone: zone,
    deviceTimeZone: deviceTimeZone,
  );
}

const _weekdayAbbreviations = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const _monthAbbreviations = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _weekdayAbbreviation(String dayKey) {
  return _weekdayAbbreviations[_ymdDate(dayKey).weekday - 1];
}

String _dayMonthLabel(
  String dayKey, {
  String planTimeZone = '',
  String? deviceTimeZone,
  DateTime? now,
}) {
  final date = _ymdDate(dayKey);
  final label = '${date.day}-${_monthAbbreviations[date.month - 1]}';
  if (!dateMoreThanTwelveMonthsAhead(
    year: date.year,
    month: date.month,
    day: date.day,
    planTimeZone: planTimeZone,
    deviceTimeZone: deviceTimeZone,
    now: now,
  )) {
    return label;
  }
  return '$label-${twoDigitYear(date.year)}';
}

/// Day headers for an itinerary and the PDF. The first activity that has a
/// start is Day 1, dated in its own zone. A later activity is dated in its
/// own zone, and the gap is kept, so six days later is Day 7. The same
/// calendar day keeps that number and does not repeat the header. A dated
/// label is `Day 1 · Mon 20-Oct`: the English weekday and the calendar date,
/// with no leading zero and a three-letter month. A date more than 12 months
/// after today in [planTimeZone] adds -yy, such as `15-Mar-27`. Each date uses
/// the matching entry in [locationTimeZones] when that entry is non-empty, and
/// [planTimeZone] otherwise. An empty zone uses [deviceTimeZone], then the
/// device zone. An activity with no start stays `Day 1` until a date exists.
/// [now] defaults to the current instant.
List<String?> planItineraryDayHeaders(
  List<DateTime?> starts, {
  String planTimeZone = '',
  String? deviceTimeZone,
  List<String>? locationTimeZones,
  DateTime? now,
}) {
  final headers = List<String?>.filled(starts.length, null);
  final dayKeys = <String?>[
    for (var index = 0; index < starts.length; index++)
      _itineraryDayKey(
        starts[index],
        _itineraryZone(
          index,
          locationTimeZones: locationTimeZones,
          planTimeZone: planTimeZone,
        ),
        deviceTimeZone: deviceTimeZone,
      ),
  ];
  String? origin;
  for (final key in dayKeys) {
    if (key != null) {
      origin = key;
      break;
    }
  }
  String? previousDay;
  for (var index = 0; index < starts.length; index++) {
    final dayKey = dayKeys[index];
    if (index != 0 && dayKey == previousDay) continue;
    previousDay = dayKey;
    final number = origin == null || dayKey == null
        ? 1
        : _dayNumber(dayKey, origin);
    headers[index] = dayKey == null
        ? 'Day $number'
        : 'Day $number · ${_weekdayAbbreviation(dayKey)} ${_dayMonthLabel(dayKey, planTimeZone: planTimeZone, deviceTimeZone: deviceTimeZone, now: now)}';
  }
  return headers;
}

/// One calendar day in the itinerary span. [label] matches the day header,
/// such as `Day 2 · Fri 2-Oct`.
class PlanItineraryDay {
  final int number;
  final String dayKey;
  final String label;

  const PlanItineraryDay({
    required this.number,
    required this.dayKey,
    required this.label,
  });
}

/// Every calendar day from the earliest start through the latest end.
/// Day 1 is the first start's calendar date, not the earliest date. A later
/// start on an earlier calendar date is included, and its number can be less
/// than 1. A day with no activity is included. Empty when nothing has a
/// start. Each instant uses the matching entry in [locationTimeZones] when
/// that entry is non-empty, and [planTimeZone] otherwise. An empty zone uses
/// [deviceTimeZone], then the device zone.
List<PlanItineraryDay> planItinerarySpan({
  required List<DateTime?> starts,
  required List<DateTime?> ends,
  String planTimeZone = '',
  String? deviceTimeZone,
  List<String>? locationTimeZones,
  DateTime? now,
}) {
  String? keyAt(int index, DateTime? instant) {
    return _itineraryDayKey(
      instant,
      _itineraryZone(
        index,
        locationTimeZones: locationTimeZones,
        planTimeZone: planTimeZone,
      ),
      deviceTimeZone: deviceTimeZone,
    );
  }

  String? origin;
  String? earliest;
  String? latest;
  for (var index = 0; index < starts.length; index++) {
    final key = keyAt(index, starts[index]);
    if (key == null) continue;
    origin ??= key;
    if (earliest == null || key.compareTo(earliest) < 0) earliest = key;
    if (latest == null || key.compareTo(latest) > 0) latest = key;
  }
  if (origin == null || earliest == null || latest == null) return const [];
  final dayOrigin = origin;
  final first = earliest;
  var last = latest;
  final count = ends.length < starts.length ? ends.length : starts.length;
  for (var index = 0; index < count; index++) {
    final key = keyAt(index, ends[index]) ?? keyAt(index, starts[index]);
    if (key != null && key.compareTo(last) > 0) last = key;
  }

  final days = <PlanItineraryDay>[];
  var cursor = _ymdDate(first);
  final endDate = _ymdDate(last);
  while (!cursor.isAfter(endDate)) {
    final key = _ymd(cursor.year, cursor.month, cursor.day);
    final number = _dayNumber(key, dayOrigin);
    days.add(
      PlanItineraryDay(
        number: number,
        dayKey: key,
        label:
            'Day $number · ${_weekdayAbbreviation(key)} ${_dayMonthLabel(key, planTimeZone: planTimeZone, deviceTimeZone: deviceTimeZone, now: now)}',
      ),
    );
    cursor = DateTime.utc(cursor.year, cursor.month, cursor.day + 1);
  }
  return days;
}

/// Activity indexes for each day in [days], in [starts] order. A day with no
/// start is an empty list. A null start is not placed on a day. Each start
/// uses the matching entry in [locationTimeZones] when that entry is
/// non-empty, and [planTimeZone] otherwise.
List<List<int>> planItineraryDayIndexes({
  required List<DateTime?> starts,
  required List<PlanItineraryDay> days,
  String planTimeZone = '',
  String? deviceTimeZone,
  List<String>? locationTimeZones,
}) {
  final buckets = <String, List<int>>{
    for (final day in days) day.dayKey: <int>[],
  };
  for (var index = 0; index < starts.length; index++) {
    final key = _itineraryDayKey(
      starts[index],
      _itineraryZone(
        index,
        locationTimeZones: locationTimeZones,
        planTimeZone: planTimeZone,
      ),
      deviceTimeZone: deviceTimeZone,
    );
    if (key == null) continue;
    final bucket = buckets[key];
    if (bucket != null) bucket.add(index);
  }
  return [for (final day in days) buckets[day.dayKey] ?? <int>[]];
}

const String archivedPlanMessage = 'This plan is archived.';

const guestHiddenFieldNames = <String>[
  'destination',
  'budget',
  'cost',
  'bookingReference',
  'details',
];

const guestHiddenFieldLabels = <String, String>{
  'destination': 'Destination',
  'budget': 'Budget',
  'cost': 'Cost',
  'bookingReference': 'Confirmation / Booking Reference',
  'details': 'Details',
};

/// True when a Guest should not see [field]. Owner and Collaborator still see it.
bool guestCannotSeeField(String? storedRole, List<String> hiddenFields, String field) {
  if (storedRole?.trim() != 'Guest') return false;
  return hiddenFields.contains(field);
}

/// Plan chat for Guests. Missing and unknown values stay read-only.
const String guestChatInteract = 'interact';
const String guestChatReadOnly = 'read_only';
const String guestChatNone = 'none';

String guestChatModeOf(String? value) {
  switch (value?.trim()) {
    case guestChatInteract:
    case guestChatReadOnly:
    case guestChatNone:
      return value!.trim();
    default:
      return guestChatReadOnly;
  }
}

bool storedRoleIsGuest(String? storedRole) {
  switch (storedRole?.trim().toLowerCase()) {
    case 'guest':
    case 'wanderer':
      return true;
    default:
      return false;
  }
}

/// True when [userId] originally owns this linked plan.
bool isLinkedPlanOwner(Plan plan, String? userId) {
  final id = userId?.trim() ?? '';
  if (id.isEmpty) return false;
  return plan.sourcePlanId.trim().isNotEmpty && plan.ownerId.trim() == id;
}

/// Edit is available to Owner or Collaborator, and to the original owner of a
/// linked plan even when the stored role is Guest or the trial has ended.
bool canShowPlanEdit({
  required Plan plan,
  required String? storedRole,
  required String? userId,
}) {
  if (isLinkedPlanOwner(plan, userId)) return true;
  final role = storedRole?.trim();
  return (role == 'Owner' || role == 'Collaborator') && !plan.trialReadOnly;
}

/// Delete is available to the Owner, and to the original owner of a linked
/// plan even when the stored role is Guest or the trial has ended.
bool canShowPlanDelete({
  required Plan plan,
  required String? storedRole,
  required String? userId,
  required bool readOnly,
}) {
  if (isLinkedPlanOwner(plan, userId)) return true;
  return storedRole?.trim() == 'Owner' && !readOnly && !plan.trialReadOnly;
}

/// Owner and Collaborator can send. A Guest can send only in interact mode.
bool guestChatAllowsSend(String? storedRole, String? mode) {
  final role = storedRole?.trim();
  if (role == 'Owner' || role == 'Collaborator') return true;
  return storedRoleIsGuest(storedRole) && guestChatModeOf(mode) == guestChatInteract;
}

/// A Guest in none mode cannot open or read plan chat.
bool guestChatUnavailable(String? storedRole, String? mode) {
  return storedRoleIsGuest(storedRole) && guestChatModeOf(mode) == guestChatNone;
}

/// A missing plan clock stays 24-hour. New plans store "12" or "24".
String _planTimeFormat(dynamic value) {
  return _stringValue(value).trim() == '12' ? '12' : '24';
}

String _stringValue(dynamic value, {String fallback = ''}) {
  if (value == null) return fallback;
  if (value is Map) {
    final id = value['_id'] ?? value['id'];
    if (id != null) return id.toString();
  }
  final text = value.toString();
  return text.isEmpty ? fallback : text;
}

DateTime? _dateValue(dynamic value) {
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}

List<String> _stringList(dynamic value) {
  if (value is! List) return [];
  return value.map((item) => item.toString()).toList();
}

List<PlanUser> _participants(dynamic value) {
  if (value is! List) return [];
  final people = <PlanUser>[];
  for (final item in value) {
    if (item is! Map) continue;
    final map = Map<String, dynamic>.from(item);
    final userId = map['userId'];
    if (userId is Map) {
      map['userId'] = _stringValue(userId);
    } else if (userId != null) {
      map['userId'] = userId.toString();
    }
    people.add(PlanUser.fromJson(map));
  }
  return people;
}

class Plan {
  final String id;
  final String type;
  final String name;
  final String destination;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool autoCalculateStartDate;
  final bool autoCalculateEndDate;
  final String location;
  final double? budget;
  final String planningState; // "initial", "reviewing", "complete"
  final String timeZone;
  /// "12" or "24". Missing stored values stay 24-hour.
  final String timeFormat;

  /// Hours before the activity start that directions use the device.
  /// Null means use the viewer's profile default.
  final int? directionsPreVisitHours;

  /// Hours after the activity start that directions still use the device.
  /// Null means use the viewer's profile default.
  final int? directionsPostVisitHours;
  final String roomLabel;
  final List<PlanUser> participants;
  final String ownerId;
  final List<String> activityIds; // Links to activities
  final DateTime createdAt;
  final DateTime? earliestStart;
  final DateTime? latestEnd;
  final String sourcePlanId;
  final String basedOnTemplateId;
  final String basedOnTitle;
  final String basedOnCreator;
  final List<String> linkedActivityIds;
  final DateTime? linkStart;
  final DateTime? linkEnd;
  final List<String> hiddenFields;
  final bool detailsRichText;
  final String guestChatMode;
  final String status;
  final String archiveDescription;
  final DateTime? archivedAt;
  final String archivedBy;
  final bool trialReadOnly;

  bool get isArchived => status == 'archived';

  Plan({
    required this.id, // planID?
    required this.type,
    required this.name,
    required this.destination,
    required this.startDate,
    required this.endDate,
    required this.autoCalculateStartDate,
    required this.autoCalculateEndDate,
    required this.location,
    required this.budget,
    required this.planningState,
    required this.timeZone,
    this.timeFormat = '24',
    this.directionsPreVisitHours,
    this.directionsPostVisitHours,
    this.roomLabel = 'Room',
    this.participants = const [],
    required this.ownerId,
    this.activityIds = const [],
    required this.createdAt,
    this.earliestStart,
    this.latestEnd,
    this.sourcePlanId = '',
    this.basedOnTemplateId = '',
    this.basedOnTitle = '',
    this.basedOnCreator = '',
    this.linkedActivityIds = const [],
    this.linkStart,
    this.linkEnd,
    this.hiddenFields = const [],
    this.detailsRichText = false,
    this.guestChatMode = guestChatReadOnly,
    this.status = 'active',
    this.archiveDescription = '',
    this.archivedAt,
    this.archivedBy = '',
    this.trialReadOnly = false,
  });

  /// Same plan with the name and time zone from a saved itinerary snapshot.
  Plan withSavedHeader({required String name, required String timeZone}) {
    return Plan(
      id: id,
      type: type,
      name: name,
      destination: destination,
      startDate: startDate,
      endDate: endDate,
      autoCalculateStartDate: autoCalculateStartDate,
      autoCalculateEndDate: autoCalculateEndDate,
      location: location,
      budget: budget,
      planningState: planningState,
      timeZone: timeZone,
      timeFormat: timeFormat,
      directionsPreVisitHours: directionsPreVisitHours,
      directionsPostVisitHours: directionsPostVisitHours,
      roomLabel: roomLabel,
      participants: participants,
      ownerId: ownerId,
      activityIds: activityIds,
      createdAt: createdAt,
      earliestStart: earliestStart,
      latestEnd: latestEnd,
      sourcePlanId: sourcePlanId,
      basedOnTemplateId: basedOnTemplateId,
      basedOnTitle: basedOnTitle,
      basedOnCreator: basedOnCreator,
      linkedActivityIds: linkedActivityIds,
      linkStart: linkStart,
      linkEnd: linkEnd,
      hiddenFields: hiddenFields,
      detailsRichText: detailsRichText,
      guestChatMode: guestChatMode,
      status: status,
      archiveDescription: archiveDescription,
      archivedAt: archivedAt,
      archivedBy: archivedBy,
      trialReadOnly: trialReadOnly,
    );
  }

  factory Plan.fromJson(Map<String, dynamic> json) {
    /*
    logger.i(
      'Raw participants JSON: ${json['participants']} (type: ${json['participants'].runtimeType})',
    ); // Debug: See backend format
    final rawList = json['participants'] ?? [];
    logger.i('Raw list length: ${rawList.length}'); // Debug: Length before map
    final parsedList = (json['participants'] ?? [])
    .map<PlanUser>((p) => PlanUser.fromJson(p as Map<String, dynamic>))
    .toList(),
    logger.i(
      'Parsed participants length: ${parsedList.length} (type: ${parsedList.runtimeType})',
    ); // Debug: After map
    */

    return Plan(
      id: _stringValue(json['id'] ?? json['_id']),
      type: _stringValue(json['type']),
      name: _stringValue(json['name']),
      destination: _stringValue(json['destination']),
      startDate: _dateValue(json['startDate']),
      endDate: _dateValue(json['endDate']),
      autoCalculateStartDate: json['autoCalculateStartDate'] ?? false,
      autoCalculateEndDate: json['autoCalculateEndDate'] ?? false,
      location: _stringValue(json['location']),
      budget: json['budget'] is num ? (json['budget'] as num).toDouble() : null,
      planningState: _stringValue(json['planningState'], fallback: 'initial'),
      timeZone: _stringValue(json['timeZone']).trim(),
      timeFormat: _planTimeFormat(json['timeFormat']),
      directionsPreVisitHours: planDirectionsPreVisitHours(
        json['directionsPreVisitHours'],
      ),
      directionsPostVisitHours: planDirectionsPostVisitHours(
        json['directionsPostVisitHours'],
      ),
      roomLabel: displayRoomLabel(json['roomLabel']?.toString()),
      participants: _participants(json['participants']),
      activityIds: _stringList(json['eventIds'] ?? json['activityIds']),
      ownerId: _stringValue(json['ownerId']),
      createdAt:
          _dateValue(json['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      earliestStart: _dateValue(json['earliestStart']),
      latestEnd: _dateValue(json['latestEnd']),
      sourcePlanId: _stringValue(json['sourcePlanId']),
      basedOnTemplateId: _stringValue(json['basedOnTemplateId']),
      basedOnTitle: _stringValue(json['basedOnTitle']),
      basedOnCreator: _stringValue(json['basedOnCreator']),
      linkedActivityIds: _stringList(json['linkedActivityIds']),
      linkStart: _dateValue(json['linkStart']),
      linkEnd: _dateValue(json['linkEnd']),
      hiddenFields: _stringList(json['hiddenFields']),
      detailsRichText: json['detailsRichText'] == true,
      guestChatMode: guestChatModeOf(json['guestChatMode']?.toString()),
      status: _stringValue(json['status'], fallback: 'active'),
      archiveDescription: _stringValue(json['archiveDescription']),
      archivedAt: _dateValue(json['archivedAt']),
      archivedBy: _stringValue(json['archivedBy']),
      trialReadOnly: json['trialReadOnly'] == true,
    );
  }
  /*
  // Factory to create from JSON (for API responses from backend)
  factory Plan.fromJson(Map<String, dynamic> json) {
    return Plan(
      id: json['_id'] ?? '',
      type: json['type'] ?? '',
      name: json['name'] ?? '',
      destination: json['destination'] ?? '',
      startDate: DateTime.parse(
        json['startDate'] ?? DateTime.now().toIso8601String(),
      ),
      endDate: DateTime.parse(
        json['endDate'] ?? DateTime.now().toIso8601String(),
      ),
      autoCalculateStartDate: json['autoCalculateStartDate'] ?? false,
      autoCalculateEndDate: json['autoCalculateEndDate'] ?? false,
      location: json['location'] ?? '',
      budget: (json['budget'] ?? 0.0).toDouble(),
      planningState: json['planningState'] ?? 'initial',
      timeZone: json['timeZone'] ?? 'UTC',
      participants: (json['participants'] ?? [])
          .map((p) => PlanUser.fromJson(p))
          .toList(),
      ownerId: json['ownerId'] ?? '',
      activityIds: List<String>.from(json['eventIds'] ?? []),
      createdAt: DateTime.parse(
        json['createdAt'] ?? DateTime.now().toIso8601String(),
      ),
    );
  }
  */

  // To JSON for API sends
  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'name': name,
      'destination': destination,
      'startDate': startDate?.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
      'autoCalculateStartDate': autoCalculateStartDate,
      'autoCalculateEndDate': autoCalculateEndDate,
      'location': location,
      'budget': budget,
      'planningState': planningState,
      'participants': participants
          .map((p) => p.toJson())
          .toList(), // Serialize list
      'timeZone': timeZone,
      'roomLabel': roomLabel,
      'ownerId': ownerId,
    };
  }
}
