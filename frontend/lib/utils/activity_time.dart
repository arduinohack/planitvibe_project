import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'clock_format.dart';

const activityZoneChoices = <String>[
  'UTC',
  'America/New_York',
  'America/Chicago',
  'America/Denver',
  'America/Phoenix',
  'America/Los_Angeles',
  'America/Anchorage',
  'Pacific/Honolulu',
  'Europe/London',
  'Europe/Paris',
  'Europe/Rome',
  'Asia/Tokyo',
  'Australia/Sydney',
];

const _zoneRegionNames = <String, String>{
  'America/New_York': 'Eastern',
  'America/Chicago': 'Central',
  'America/Denver': 'Mountain',
  'America/Phoenix': 'Arizona',
  'America/Los_Angeles': 'Pacific',
  'America/Anchorage': 'Alaska',
  'Pacific/Honolulu': 'Hawaii',
  'Europe/London': 'British',
  'Europe/Paris': 'Central European',
  'Europe/Rome': 'Central European',
  'Asia/Tokyo': 'Japan',
  'Australia/Sydney': 'Australian Eastern',
};

bool _zonesReady = false;

void _ensureZones() {
  if (_zonesReady) return;
  tzdata.initializeTimeZones();
  _zonesReady = true;
}

tz.Location _location(String zone) {
  _ensureZones();
  final name = zone.trim().isEmpty ? 'UTC' : zone.trim();
  try {
    return tz.getLocation(name);
  } catch (_) {
    return tz.UTC;
  }
}

class ActivityClock {
  final int year;
  final int month;
  final int day;
  final int hour;
  final int minute;
  final String abbreviation;

  const ActivityClock({
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.minute,
    required this.abbreviation,
  });
}

ActivityClock clockInZone(DateTime instant, String zone) {
  final zoned = tz.TZDateTime.from(instant.toUtc(), _location(zone));
  return ActivityClock(
    year: zoned.year,
    month: zoned.month,
    day: zoned.day,
    hour: zoned.hour,
    minute: zoned.minute,
    abbreviation: zoned.timeZoneName,
  );
}

DateTime instantFromWall({
  required int year,
  required int month,
  required int day,
  required int hour,
  required int minute,
  required String zone,
}) {
  return tz.TZDateTime(
    _location(zone),
    year,
    month,
    day,
    hour,
    minute,
  ).toUtc();
}

DateTime? wallValue(DateTime? instant, String zone) {
  if (instant == null) return null;
  final clock = clockInZone(instant, zone);
  return DateTime.utc(clock.year, clock.month, clock.day, clock.hour, clock.minute);
}

String _regionFromZoneId(String zone) {
  final slash = zone.lastIndexOf('/');
  final last = slash >= 0 ? zone.substring(slash + 1) : zone;
  return last.replaceAll('_', ' ');
}

/// Region plus ST or DT for this instant. UTC stays UTC. The stored zone is the IANA name.
String zoneDaylightLabel(DateTime instant, String zone) {
  final name = zone.trim();
  if (name.isEmpty || name.toUpperCase() == 'UTC') return 'UTC';
  final location = _location(name);
  if (location == tz.UTC) return 'UTC';
  final zoned = tz.TZDateTime.from(instant.toUtc(), location);
  final region = _zoneRegionNames[location.name] ?? _regionFromZoneId(location.name);
  return '$region ${zoned.timeZone.isDst ? 'DT' : 'ST'}';
}

String zoneAbbreviation(DateTime instant, String zone) {
  return zoneDaylightLabel(instant, zone);
}

/// Wall clock in [zone] as m/d plus the plan clock. A missing instant is "not set".
/// Omitted [timeFormat] stays 24-hour so existing labels keep their digits.
String itineraryClockLabel(
  DateTime? instant,
  String zone, {
  String timeFormat = '24',
}) {
  if (instant == null) return 'not set';
  final clock = clockInZone(instant, zone);
  return '${clock.month}/${clock.day} ${formatClock(clock.hour, clock.minute, timeFormat)}';
}

List<String> activityZoneOptions(String selected) {
  final zone = selected.trim();
  if (zone.isEmpty || activityZoneChoices.contains(zone)) {
    return activityZoneChoices;
  }
  return [zone, ...activityZoneChoices];
}

/// Plan editor choices. The stored value is the IANA name. EST and EDT are not choices.
const planZoneChoices = <String>[
  'America/New_York',
  'America/Chicago',
  'America/Denver',
  'America/Los_Angeles',
  'America/Anchorage',
  'Pacific/Honolulu',
  'America/Phoenix',
  'UTC',
];

const planZonePlaceLabels = <String, String>{
  'America/New_York': 'Eastern',
  'America/Chicago': 'Central',
  'America/Denver': 'Mountain',
  'America/Los_Angeles': 'Pacific',
  'America/Anchorage': 'Alaska',
  'Pacific/Honolulu': 'Hawaii',
  'America/Phoenix': 'Arizona',
  'UTC': 'UTC',
};

String planZoneMenuLabel(String zone) {
  final name = zone.trim();
  if (name.isEmpty || name == 'UTC') return 'UTC';
  final place = planZonePlaceLabels[name];
  if (place == null) return name;
  return '$place · $name';
}

List<String> planZoneOptions(String selected) {
  final zone = selected.trim();
  if (zone.isEmpty || planZoneChoices.contains(zone)) {
    return planZoneChoices;
  }
  return [zone, ...planZoneChoices];
}

/// Day of [above] in [zone], keeping [current]'s hour and minute.
/// A missing [current] uses the hour and minute of [above].
/// A missing [above] returns null.
DateTime? sameDayKeepingTime({
  required DateTime? above,
  required DateTime? current,
  required String zone,
}) {
  if (above == null) return null;
  final named = zone.trim().isEmpty ? 'UTC' : zone.trim();
  final day = clockInZone(above.toUtc(), named);
  final time = current == null ? day : clockInZone(current.toUtc(), named);
  return instantFromWall(
    year: day.year,
    month: day.month,
    day: day.day,
    hour: time.hour,
    minute: time.minute,
    zone: named,
  );
}

/// [minutes] later than [instant]. The result is a UTC instant.
DateTime shiftByMinutes(DateTime instant, int minutes) {
  return instant.toUtc().add(Duration(minutes: minutes));
}

/// 8:30 AM on the next calendar day in [planTimeZone].
DateTime nextPlanMorning(DateTime current, String planTimeZone) {
  final zone = planTimeZone.trim().isEmpty ? 'UTC' : planTimeZone.trim();
  final clock = clockInZone(current.toUtc(), zone);
  final nextDay = DateTime.utc(clock.year, clock.month, clock.day).add(
    const Duration(days: 1),
  );
  return instantFromWall(
    year: nextDay.year,
    month: nextDay.month,
    day: nextDay.day,
    hour: 8,
    minute: 30,
    zone: zone,
  );
}

/// Plan start and end button. The clock is the wall time in [zone].
/// A July Eastern instant reads Eastern DT. A January Eastern instant reads Eastern ST.
String planClockButtonLabel(
  DateTime? instant,
  String zone, {
  String timeFormat = '24',
}) {
  if (instant == null) return 'Choose date and time';
  final named = zone.trim().isEmpty ? 'UTC' : zone.trim();
  return '${itineraryClockLabel(instant, named, timeFormat: timeFormat)} ${zoneDaylightLabel(instant, named)}';
}
