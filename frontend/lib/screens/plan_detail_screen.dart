import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api/plan_title_image.dart';
import '../config/config.dart';
import '../config/constants.dart';
import '../models/activity.dart';
import '../models/activity_reaction.dart';
import '../models/airport.dart';
import '../utils/airline_catalog.dart';
import '../utils/airlines.dart';
import '../models/plan.dart';
import '../models/plan_member.dart';
import '../models/plan_role_label.dart';
import '../presence/plan_presence.dart';
import '../providers/plan_provider.dart';
import '../providers/user_provider.dart';
import '../utils/ai_command_history.dart';
import '../utils/activity_chain.dart';
import '../utils/activity_type_icon.dart';
import '../utils/activity_link.dart';
import '../utils/activity_clock_sheet.dart';
import '../utils/plan_day_times.dart';
import '../utils/plan_day_progress.dart';
import '../utils/activity_duration_format.dart';
import '../utils/activity_time.dart';
import '../utils/place_zone.dart';
import '../utils/clock_format.dart';
import '../utils/airport_catalog.dart';
import '../utils/airports.dart';
import '../utils/details_markdown.dart';
import '../utils/directions_window.dart';
import '../utils/event_rooms.dart';
import '../utils/boat_navigation.dart';
import '../utils/flight_path.dart';
import '../utils/itinerary_cache.dart';
import '../utils/itinerary_cache_binding.dart';
import '../utils/logger.dart';
import '../utils/place_suggestion_fill.dart';
import '../utils/plus_upgrade.dart';
import '../utils/place_suggestion_lines.dart';
import '../utils/plan_pdf.dart';
import '../widgets/activity_attachments.dart';
import '../widgets/activity_form_layout.dart';
import '../widgets/airport_code_field.dart';
import '../widgets/compact_date_time_picker.dart';
import '../widgets/plan_kind_fields.dart';
import '../widgets/activity_weather_line.dart';
import '../widgets/flight_path_map.dart';
import '../widgets/itinerary_ad_banner.dart';
import '../widgets/plan_title_image.dart';
import '../widgets/logout_action.dart';
import '../utils/google_calendar_copy.dart';
import 'activity_history_screen.dart';
import 'chat_screen.dart';
import 'find_start_dates_screen.dart';
import 'login_screen.dart';
import 'plan_people_screen.dart';

export '../widgets/activity_form_layout.dart';

const activityTypes = [
  'flight',
  'train',
  'drive',
  'boating',
  'ferry',
  'car_service',
  'public_transport',
  'walking_or_cycling',
  'dining',
  'lodging',
  'tour',
  'attraction',
  'cruise',
  'ceremony',
  'reception',
  'shuttle',
  'custom',
  'activity',
];

const _activityTypeLabels = {
  'flight': 'Flight',
  'train': 'Train',
  // Stored train_ferry rows still display as Train until migration runs.
  'train_ferry': 'Train',
  'trainferry': 'Train',
  'drive': 'Drive',
  'boating': 'Boating',
  'ferry': 'Ferry',
  // Stored car rows still display as Drive until migrate-car-to-drive.js runs.
  'car': 'Drive',
  'car_service': 'Car Service',
  'public_transport': 'Public Transport',
  'walking_or_cycling': 'Walking/Cycling',
  'dining': 'Dining',
  'lodging': 'Hotel/Lodging',
  // Stored hotel rows still display as Hotel/Lodging.
  'hotel': 'Hotel/Lodging',
  'tour': 'Tour',
  'attraction': 'Attraction',
  'cruise': 'Cruise',
  'ceremony': 'Ceremony',
  'reception': 'Reception',
  'shuttle': 'Shuttle',
  'custom': 'Custom',
  'activity': 'Activity',
};

String activityTypeLabel(String type) {
  final known = _activityTypeLabels[type.trim().toLowerCase()];
  if (known != null) return known;
  return type;
}

enum _ActivityInput {
  type,
  name,
  shuttleOrigin,
  shuttleOriginCountry,
  shuttleDestination,
  start,
  end,
  duration,
  legs,
  location,
  placeId,
  details,
  bookingReference,
  cost,
  gate,
  baggage,
  room,
}

/// Type-specific fields. Shared groups always include name, time, cost,
/// booking reference, and details. These sets add the fields a type keeps.
const _locationTypes = {
  'activity',
  'drive',
  'boating',
  'car_service',
  'carservice',
  'public_transport',
  'walking_or_cycling',
  'dining',
  'lodging',
  'tour',
  'attraction',
  'cruise',
  'ceremony',
  'reception',
  'custom',
  'ferry',
  'bus',
  'walk',
};

const _placeIdTypes = {
  'activity',
  'drive',
  'boating',
  'car_service',
  'carservice',
  'public_transport',
  'walking_or_cycling',
  'shuttle',
  'dining',
  'lodging',
  'tour',
  'attraction',
  'ceremony',
  'reception',
  'cruise',
  'custom',
  'flight',
  'train',
  'ferry',
  'bus',
  'transport',
  'taxi',
  'walk',
};

const _routePlaceTypes = {'shuttle', 'cruise'};

const _endpointPairTypes = {'train', 'boating', 'ferry'};

const _roomTypes = {'lodging', 'ceremony', 'reception'};

const _serviceProviderTypes = {
  'flight',
  'train',
  'carrental',
  'car_rental',
  'car_service',
  'carservice',
  'bus',
  'lodging',
  'tour',
  'transport',
  'cruise',
};

String _storedTypeKey(String type) {
  final key = type.trim().toLowerCase();
  // train_ferry is the previous stored value. Reads still treat it as train.
  if (key == 'train_ferry' || key == 'trainferry') return 'train';
  return key;
}

bool _typeUsesLocation(String type) =>
    _locationTypes.contains(_storedTypeKey(type));

bool _typeUsesPlaceId(String type) =>
    _placeIdTypes.contains(_storedTypeKey(type));

bool _typeUsesRoutePlaces(String type) =>
    _routePlaceTypes.contains(_storedTypeKey(type));

bool _typeUsesEndpointPair(String type) =>
    _endpointPairTypes.contains(_storedTypeKey(type));

bool _typeKeepsTravelEndpoints(String type) {
  final key = _storedTypeKey(type);
  return key == 'flight' || _endpointPairTypes.contains(key);
}

/// Origin and destination Place IDs stay on types that store that pair.
bool _typeKeepsEndpointPlaceIds(String type) {
  final key = _storedTypeKey(type);
  return key == 'shuttle' ||
      key == 'train' ||
      key == 'cruise' ||
      key == 'boating' ||
      key == 'ferry';
}

bool _typeUsesRoom(String type) => _roomTypes.contains(_storedTypeKey(type));

bool _typeUsesStayOverlapIgnore(String type) {
  final key = _storedTypeKey(type);
  return key == 'lodging' || key == 'cruise';
}

bool _typeUsesFlightFields(String type) => _storedTypeKey(type) == 'flight';

bool _typeUsesShuttleFields(String type) => _storedTypeKey(type) == 'shuttle';

bool _typeUsesServiceProvider(String type) =>
    _serviceProviderTypes.contains(_storedTypeKey(type));

bool _typeUsesCustomType(String type) => _storedTypeKey(type) == 'custom';

/// Fields the form keeps for [type]. Train and Boating add one origin pair.
Set<String> activityTypeFieldSet(String type) {
  return {
    'name',
    'start',
    'end',
    'duration',
    'details',
    'cost',
    'bookingReference',
    if (_typeUsesLinks(type)) 'links',
    if (_typeUsesLocation(type)) 'location',
    if (_typeUsesPlaceId(type)) 'googlePlaceId',
    if (_typeUsesRoom(type)) 'roomNumber',
    if (_typeUsesStayOverlapIgnore(type)) 'ignoreOverlaps',
    if (_typeUsesRoutePlaces(type)) 'route',
    if (_typeUsesEndpointPair(type)) ...{
      'origin',
      'destination',
      'originTimeZone',
      'destinationTimeZone',
      'originGooglePlaceId',
      'destinationGooglePlaceId',
    },
    if (_typeUsesFlightFields(type)) 'legs',
    if (_typeUsesServiceProvider(type)) 'serviceProvider',
    if (_typeUsesShuttleFields(type)) 'originCountry',
  };
}

/// Suggest a Place is offered only for these stored activity types.
const suggestPlaceActivityTypes = <String>{
  'activity',
  'attraction',
  'ceremony',
  'dining',
  'reception',
  'tour',
};

bool activityTypeOffersPlaceSuggest(String type) {
  return suggestPlaceActivityTypes.contains(type.trim().toLowerCase());
}

/// Links are shared storage. Every stored type, including Activity, shows them.
bool _typeUsesLinks(String type) {
  return _storedTypeKey(type).isNotEmpty;
}

class _FieldHint extends StatelessWidget {
  final String message;

  const _FieldHint(this.message);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 6),
      child: const Icon(Icons.help_outline, size: 20),
    );
  }
}

/// Hover on web and desktop. Long-press on touch.
Widget _fieldTooltip(String message, Widget child) {
  if (message.isEmpty) return child;
  return Tooltip(message: message, child: child);
}

/// A text field wins the long-press gesture for selection, so touch uses a timer.
class _TextInputTooltip extends StatefulWidget {
  final String message;
  final Widget child;

  const _TextInputTooltip({required this.message, required this.child});

  @override
  State<_TextInputTooltip> createState() => _TextInputTooltipState();
}

class _TextInputTooltipState extends State<_TextInputTooltip> {
  static const _touchKinds = <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
    PointerDeviceKind.trackpad,
  };

  final GlobalKey<TooltipState> _tooltipKey = GlobalKey<TooltipState>();
  int _pressGeneration = 0;
  Offset? _downPosition;

  void _cancelPress() {
    _pressGeneration++;
    _downPosition = null;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_touchKinds.contains(event.kind)) return;
    _pressGeneration++;
    final generation = _pressGeneration;
    _downPosition = event.position;
    Future<void>.delayed(kLongPressTimeout, () {
      if (!mounted || generation != _pressGeneration) return;
      _tooltipKey.currentState?.ensureTooltipVisible();
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    final origin = _downPosition;
    if (origin == null) return;
    if ((event.position - origin).distance > kTouchSlop) _cancelPress();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      key: _tooltipKey,
      message: widget.message,
      triggerMode: TooltipTriggerMode.manual,
      child: Listener(
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: (_) => _cancelPress(),
        onPointerCancel: (_) => _cancelPress(),
        child: widget.child,
      ),
    );
  }
}

Widget _textTooltip(String message, Widget child) {
  if (message.isEmpty) return child;
  return _TextInputTooltip(message: message, child: child);
}

bool canAddActivity(String? storedRole) {
  final role = storedRole?.trim();
  return role == 'Owner' || role == 'Collaborator';
}

/// Plan a day is for Owner or Collaborator. Guests do not see the entry.
bool planDayEntryVisible({
  required String? storedRole,
  required bool trialReadOnly,
}) {
  return canAddActivity(storedRole) && !trialReadOnly;
}

bool canEditPlan(String? storedRole) {
  final role = storedRole?.trim();
  return role == 'Owner' || role == 'Collaborator';
}

String _dateTimeButtonLabel(
  DateTime? instant,
  String? zone, {
  bool showDaylightLabel = false,
  String timeFormat = '24',
  String planTimeZone = '',
}) {
  if (instant == null) return 'Choose date and time';
  final named = zone?.trim() ?? '';
  if (showDaylightLabel) {
    return planClockButtonLabel(
      instant,
      named,
      timeFormat: timeFormat,
      planTimeZone: planTimeZone,
    );
  }
  if (named.isEmpty) {
    return '${itineraryClockLabel(instant, 'UTC', timeFormat: timeFormat, planTimeZone: planTimeZone)} UTC';
  }
  return itineraryClockLabel(
    instant,
    named,
    timeFormat: timeFormat,
    planTimeZone: planTimeZone,
  );
}

DateTime _wallClock(DateTime value) {
  return DateTime(value.year, value.month, value.day, value.hour, value.minute);
}

DateTime _instantInZone(DateTime wall, String zone) {
  return instantFromWall(
    year: wall.year,
    month: wall.month,
    day: wall.day,
    hour: wall.hour,
    minute: wall.minute,
    zone: zone,
  );
}

String _pickerZoneLabel(DateTime wall, String zone) {
  return zoneDaylightLabel(_instantInZone(wall, zone), zone);
}

Future<DateTime?> _pickDateAndTime(
  BuildContext context, {
  required String label,
  required DateTime? instant,
  required String? zone,
}) async {
  final named = zone?.trim() ?? '';
  final clockZone = named.isEmpty ? 'UTC' : named;
  final seeded = instant ?? DateTime.now().toUtc();
  final wall = wallValue(seeded, clockZone);
  final clock = _wallClock(wall ?? seeded.toUtc());
  final picked = await showCompactDateTimeDialog(
    context: context,
    title: label,
    initial: clock,
    subtitle: (value) => _pickerZoneLabel(value, clockZone),
  );
  if (picked == null) return null;
  return _instantInZone(picked, clockZone);
}

/// Activity start and flight departure. An empty instant uses the activity
/// above, then 8:30 in the plan zone.
Future<DateTime?> _pickStartTime(
  BuildContext context, {
  required String label,
  required DateTime? instant,
  required String? zone,
  required String planTimeZone,
  DateTime? aboveInstant,
  DateTime? fallbackStart,
}) async {
  final named = zone?.trim() ?? '';
  final clockZone = named.isEmpty ? 'UTC' : named;
  final planZone = planTimeZone.trim().isEmpty ? 'UTC' : planTimeZone.trim();
  final seeded = instant ??
      aboveInstant ??
      fallbackStart ??
      defaultChainStart(existingStarts: const [], planTimeZone: planZone);
  final wall = wallValue(seeded, clockZone);
  final clock = _wallClock(wall ?? seeded.toUtc());
  final picked = await showCompactDateTimeDialog(
    context: context,
    title: label,
    initial: clock,
    subtitle: (value) => _pickerZoneLabel(value, clockZone),
    header: (value, replace) {
      final current = _instantInZone(value, clockZone);
      void showInstant(DateTime next) {
        final shown = wallValue(next.toUtc(), clockZone);
        if (shown == null) return;
        replace(_wallClock(shown));
      }

      final sameDayEnabled = aboveInstant != null;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ActionChip(
            label: const Text('Same day'),
            tooltip: sameDayEnabled
                ? 'Use the day of the activity above. Keeps this time, or that activity’s end time.'
                : 'No activity is above this one.',
            onPressed: sameDayEnabled
                ? () {
                    final next = sameDayKeepingTime(
                      above: aboveInstant,
                      current: current,
                      zone: clockZone,
                    );
                    if (next == null) return;
                    showInstant(next);
                  }
                : null,
          ),
          ActionChip(
            label: const Text('+30 min'),
            tooltip: '30 minutes later',
            onPressed: () => showInstant(shiftByMinutes(current, 30)),
          ),
          ActionChip(
            label: const Text('+1 hour'),
            tooltip: 'One hour later',
            onPressed: () => showInstant(shiftByMinutes(current, 60)),
          ),
          ActionChip(
            label: const Text('Next morning 8:30'),
            tooltip: '8:30 AM the next day in the plan time zone.',
            onPressed: () => showInstant(nextPlanMorning(current, planZone)),
          ),
        ],
      );
    },
  );
  if (picked == null) return null;
  return _instantInZone(picked, clockZone);
}

/// Last itinerary row that has a time. Its end, or its start when the end is empty.
DateTime? _defaultActivityStart(List<Activity> activities) {
  for (var index = activities.length - 1; index >= 0; index--) {
    final activity = activities[index];
    if (activity.endTime != null) return activity.endTime;
    if (activity.startTime != null) return activity.startTime;
  }
  return null;
}

class _ShownActivityTimes {
  final DateTime? start;
  final DateTime? end;

  const _ShownActivityTimes({this.start, this.end});
}

String _activityStartZone(Activity activity, String planZone) {
  final start = activity.startTimeZone.trim();
  if (start.isNotEmpty) return start;
  final origin = activity.originTimeZone?.trim() ?? '';
  if (origin.isNotEmpty) return origin;
  final zone = activity.timeZone.trim();
  if (zone.isNotEmpty) return zone;
  final plan = planZone.trim();
  if (plan.isNotEmpty) return plan;
  return 'UTC';
}

String _activityEndZone(Activity activity, String planZone) {
  final end = activity.endTimeZone.trim();
  if (end.isNotEmpty) return end;
  final destination = activity.destinationTimeZone?.trim() ?? '';
  if (destination.isNotEmpty) return destination;
  return _activityStartZone(activity, planZone);
}

/// Display times for the itinerary chain. Stored times are not rewritten.
List<_ShownActivityTimes> _shownActivityTimes(List<Activity> activities) {
  final shown = <_ShownActivityTimes>[];
  DateTime? anchor;
  for (final activity in activities) {
    final storedStart = activity.startTime;
    final storedEnd = activity.endTime;
    final minutes = activity.duration?.inMinutes;
    final DateTime? start;
    final DateTime? end;
    if (storedStart == null && minutes == null) {
      start = anchor;
      end = storedEnd ?? start;
    } else {
      start = storedStart ?? anchor;
      if (storedEnd != null) {
        end = storedEnd;
      } else if (minutes != null && start != null) {
        end = start.add(Duration(minutes: minutes));
      } else {
        end = null;
      }
    }
    shown.add(_ShownActivityTimes(start: start, end: end));
    anchor = end ?? start;
  }
  return shown;
}

String _pdfClock(
  DateTime? instant,
  String zone, {
  String timeFormat = '24',
  String planTimeZone = '',
}) {
  if (instant == null) return 'not set';
  final label = zoneDaylightLabel(instant, zone).trim();
  final clock = itineraryClockLabel(
    instant,
    zone,
    timeFormat: timeFormat,
    planTimeZone: planTimeZone,
  );
  if (label.isEmpty) return clock;
  return '$clock $label';
}

String _durationLabel(Activity activity) {
  final minutes = activity.duration?.inMinutes;
  if (minutes != null) return _cardHoursAndMinutes(minutes);
  final start = activity.startTime;
  final end = activity.endTime;
  if (start != null && end != null) {
    return _cardHoursAndMinutes(end.difference(start).inMinutes);
  }
  return 'not set';
}

String _detailsLabel(Activity activity, {bool richText = false}) {
  final shown = detailsForDisplay(activity.details, richText: richText);
  if (shown.isEmpty) return 'not set';
  return shown;
}

/// Card and PDF duration. 24 hours or less stays h:mm. Longer uses days.
String _cardHoursAndMinutes(int minutes) => formatActivityDuration(minutes);

String? _cardDurationLabel(Activity activity) {
  final minutes = activity.duration?.inMinutes;
  if (minutes != null) return _cardHoursAndMinutes(minutes);
  final start = activity.startTime;
  final end = activity.endTime;
  if (start != null && end != null) {
    return _cardHoursAndMinutes(end.difference(start).inMinutes);
  }
  return null;
}

Widget _cardLine(String label, String value) {
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label: ',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        TextSpan(text: value),
      ],
    ),
  );
}

void _addCardLine(List<Widget> lines, String label, String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty || text == 'not set') return;
  lines.add(_cardLine(label, text));
}

String _cardZoneName(String zone) {
  final named = zone.trim();
  return named.isEmpty ? 'UTC' : named;
}

/// Wall clock plus the three-letter code for this instant. The tooltip is the IANA name.
List<InlineSpan> _cardZoneClockSpans(
  DateTime instant,
  String zone, {
  String timeFormat = '24',
  String planTimeZone = '',
}) {
  final named = _cardZoneName(zone);
  final clock = itineraryClockLabel(
    instant,
    named,
    timeFormat: timeFormat,
    planTimeZone: planTimeZone,
  );
  final code = clockInZone(instant, named).abbreviation.trim();
  return [
    TextSpan(text: code.isEmpty ? clock : '$clock '),
    if (code.isNotEmpty)
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: _fieldTooltip(named, Text(code)),
      ),
  ];
}

Widget _cardClockLine(
  String label,
  DateTime instant,
  String zone, {
  String timeFormat = '24',
  String planTimeZone = '',
}) {
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label: ',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        ..._cardZoneClockSpans(
          instant,
          zone,
          timeFormat: timeFormat,
          planTimeZone: planTimeZone,
        ),
      ],
    ),
  );
}

Widget? _flightLegCardLine(
  String label,
  FlightLeg leg,
  String startZone,
  String endZone, {
  String timeFormat = '24',
  String planTimeZone = '',
}) {
  final departureZone = leg.originTimeZone.trim().isNotEmpty
      ? leg.originTimeZone.trim()
      : startZone;
  final arrivalZone = leg.destinationTimeZone.trim().isNotEmpty
      ? leg.destinationTimeZone.trim()
      : endZone;
  final spans = <InlineSpan>[];

  void addPiece(String text) {
    final piece = text.trim();
    if (piece.isEmpty || piece == 'not set') return;
    if (spans.isNotEmpty) spans.add(const TextSpan(text: ', '));
    spans.add(TextSpan(text: piece));
  }

  void addClock(DateTime? instant, String zone) {
    if (instant == null) return;
    if (spans.isNotEmpty) spans.add(const TextSpan(text: ', '));
    spans.addAll(
      _cardZoneClockSpans(
        instant,
        zone,
        timeFormat: timeFormat,
        planTimeZone: planTimeZone,
      ),
    );
  }

  final flightNumber = leg.flightNumber.trim();
  if (flightNumber.isNotEmpty) {
    addPiece(flightNumber);
    final airline = airlineNameForFlight(airlineCatalog.airlines, flightNumber);
    if (airline.isNotEmpty) addPiece(airline);
  }
  addPiece(codedPlaceLabel(leg.originCode, leg.origin));
  addClock(leg.departure, departureZone);
  final minutes = _shownLegMinutes(leg);
  if (minutes != null) addPiece('$minutes min');
  addPiece(codedPlaceLabel(leg.destinationCode, leg.destination));
  addClock(leg.arrival, arrivalZone);
  if (spans.isEmpty) return null;
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label: ',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        ...spans,
      ],
    ),
  );
}

int? _shownLegMinutes(FlightLeg leg) {
  final stored = leg.durationMinutes;
  if (stored != null) return stored;
  final departure = leg.departure;
  final arrival = leg.arrival;
  if (departure == null || arrival == null || arrival.isBefore(departure)) {
    return null;
  }
  return arrival.difference(departure).inMinutes;
}

class _ActivityCardContent {
  final List<Widget> above;
  final List<Widget> below;

  const _ActivityCardContent({required this.above, required this.below});
}

String _readActivityType(String stored) {
  final key = stored.trim().toLowerCase();
  if (key == 'car') return 'drive';
  if (key == 'hotel') return 'lodging';
  if (key == 'train_ferry' || key == 'trainferry') return 'train';
  return stored;
}

String _activityStoredType(Activity activity) {
  final label = activity.typeLabel.trim();
  if (label.isNotEmpty) return _readActivityType(label);
  return _readActivityType(activity.type.name);
}

_ActivityCardContent _activityCardContent(
  Activity activity,
  _ShownActivityTimes times,
  String planZone, {
  Set<String> hiddenFields = const {},
  bool detailsRichText = false,
  String timeFormat = '24',
}) {
  final above = <Widget>[];
  final below = <Widget>[];
  final storedType = _activityStoredType(activity);
  final startZone = _activityStartZone(activity, planZone);
  final endZone = _activityEndZone(activity, planZone);
  final start = times.start;
  if (start != null) {
    above.add(
      _cardClockLine(
        'Start',
        start,
        startZone,
        timeFormat: timeFormat,
        planTimeZone: planZone,
      ),
    );
  }
  final end = times.end;
  if (end != null) {
    above.add(
      _cardClockLine(
        'End',
        end,
        endZone,
        timeFormat: timeFormat,
        planTimeZone: planZone,
      ),
    );
  }
  _addCardLine(above, 'Duration', _cardDurationLabel(activity));
  if (!hiddenFields.contains('details')) {
    final details = activity.details?.trim() ?? '';
    if (details.isNotEmpty && details != 'not set') {
      above.add(
        DetailsCardLine(text: details, richText: detailsRichText),
      );
    }
  }
  final cost = activity.cost;
  if (cost != null && !hiddenFields.contains('cost')) {
    final mark = activity.costType == CostType.actual ? 'act' : 'est';
    _addCardLine(above, 'Cost($mark)', formatPlanMoney(cost));
  }
  if (_typeUsesFlightFields(storedType)) {
    for (var index = 0; index < activity.legs.length; index++) {
      final line = _flightLegCardLine(
        'Leg ${index + 1}',
        activity.legs[index],
        startZone,
        endZone,
        timeFormat: timeFormat,
        planTimeZone: planZone,
      );
      if (line != null) below.add(line);
    }
    _addCardLine(below, 'Gate', activity.gate);
    _addCardLine(below, 'Baggage claim', activity.baggageClaim);
  }
  if (_typeUsesRoutePlaces(storedType) || _typeUsesEndpointPair(storedType)) {
    _addCardLine(below, 'Origin', activity.origin);
    if (_typeUsesShuttleFields(storedType)) {
      _addCardLine(below, 'Origin country', activity.originCountry);
    }
    _addCardLine(below, 'Destination', activity.destination);
  }
  final placeId = activity.googlePlaceId.trim();
  final placeReplacesLocation =
      _typeUsesPlaceId(storedType) && placeId.isNotEmpty;
  final storedKey = _storedTypeKey(storedType);
  final showStoredLocation = _typeUsesLocation(storedType)
      || storedKey == 'train'
      || storedKey == 'flight';
  if (showStoredLocation && !placeReplacesLocation) {
    _addCardLine(below, 'Location', activity.location);
  }
  if (!hiddenFields.contains('bookingReference')) {
    _addCardLine(
      below,
      'Confirmation / Booking Reference',
      activity.bookingReference,
    );
  }
  if (_typeUsesRoom(storedType)) {
    _addCardLine(below, 'Room number', activity.roomNumber);
  }
  if (_typeUsesServiceProvider(storedType)) {
    _addCardLine(below, 'Service provider', activity.serviceProvider);
  }
  if (_typeUsesLinks(storedType)) {
    for (final link in activity.urlLinks) {
      final url = link.linkUrl.trim();
      if (url.isEmpty) continue;
      final label = activityLinkLabel(
        linkTitle: link.linkTitle,
        linkName: link.linkName,
        linkUrl: url,
      );
      if (label.isEmpty) continue;
      below.add(_ActivityLinkShortcut(label: label, url: url));
    }
  }
  if (_typeUsesCustomType(storedType)) {
    _addCardLine(below, 'Custom type', activity.customType);
  }
  return _ActivityCardContent(above: above, below: below);
}

bool _isDirectionsStop(Activity activity) {
  if (activity.googlePlaceId.trim().isNotEmpty) return true;
  return (activity.location?.trim().isNotEmpty ?? false);
}

String _directionsPlaceText(Activity activity) {
  final location = activity.location?.trim() ?? '';
  if (location.isNotEmpty) return location;
  final name = activity.name.trim();
  if (name.isNotEmpty) return name;
  return activity.googlePlaceId.trim();
}

/// Nearest earlier row in [sorted] that has a place id or a location.
Activity? _priorDirectionsStop(List<Activity> sorted, Activity activity) {
  final id = activity.id?.trim() ?? '';
  var index = id.isEmpty
      ? -1
      : sorted.lastIndexWhere((item) => (item.id?.trim() ?? '') == id);
  if (index < 0) {
    index = sorted.lastIndexWhere((item) => identical(item, activity));
  }
  if (index < 0) return null;
  for (var earlier = index - 1; earlier >= 0; earlier--) {
    if (_isDirectionsStop(sorted[earlier])) return sorted[earlier];
  }
  return null;
}

/// Place a walk can start from. A train, ferry, or other endpoint type uses
/// the arrival, then the departure. Other types use Location or the Place ID.
({String text, String placeId})? walkingOriginPlace(Activity activity) {
  final type = _activityStoredType(activity);
  if (_typeUsesFlightFields(type)) {
    for (var index = activity.legs.length - 1; index >= 0; index--) {
      final arrival = activity.legs[index].destination.trim();
      if (arrival.isNotEmpty) return (text: arrival, placeId: '');
    }
    for (final leg in activity.legs) {
      final departure = leg.origin.trim();
      if (departure.isNotEmpty) return (text: departure, placeId: '');
    }
  } else if (_typeKeepsEndpointPlaceIds(type) || _typeUsesEndpointPair(type)) {
    final destinationId = activity.destinationGooglePlaceId.trim();
    final destination = (activity.destination ?? '').trim();
    if (destination.isNotEmpty || destinationId.isNotEmpty) {
      return (
        text: destination.isNotEmpty ? destination : destinationId,
        placeId: destinationId,
      );
    }
    final originId = activity.originGooglePlaceId.trim();
    final origin = (activity.origin ?? '').trim();
    if (origin.isNotEmpty || originId.isNotEmpty) {
      return (
        text: origin.isNotEmpty ? origin : originId,
        placeId: originId,
      );
    }
  }
  final placeId = activity.googlePlaceId.trim();
  final location = (activity.location ?? '').trim();
  if (location.isEmpty && placeId.isEmpty) return null;
  return (
    text: location.isNotEmpty ? location : placeId,
    placeId: placeId,
  );
}

/// Nearest earlier row that has a usable walking origin.
Activity? priorWalkingDirectionsStop(List<Activity> sorted, Activity activity) {
  final id = activity.id?.trim() ?? '';
  var index = id.isEmpty
      ? -1
      : sorted.lastIndexWhere((item) => (item.id?.trim() ?? '') == id);
  if (index < 0) {
    index = sorted.lastIndexWhere((item) => identical(item, activity));
  }
  if (index < 0) return null;
  for (var earlier = index - 1; earlier >= 0; earlier--) {
    if (walkingOriginPlace(sorted[earlier]) != null) return sorted[earlier];
  }
  return null;
}

/// True when Maps should start from the device. That is no prior stop, no
/// start time, or now is inside the pre-visit and post-visit window.
bool _directionsFromCurrentLocation({
  required Activity activity,
  required Activity? prior,
  required int bufferHours,
  required int postVisitHours,
  required DateTime now,
}) {
  return directionsUseDeviceLocation(
    start: activity.startTime,
    hasPriorStop: prior != null,
    preHours: bufferHours,
    postHours: postVisitHours,
    now: now,
  );
}

/// Guest, or a linked activity, opens the form without a Save action.
bool activityFormIsReadOnly({required bool canChange, required bool linked}) {
  return !canChange || linked;
}

/// Select mode is for Owner or Collaborator while the plan can still be edited.
bool activitySelectVisible({
  required String? storedRole,
  required bool trialReadOnly,
  required bool readOnly,
}) {
  return canAddActivity(storedRole) && !trialReadOnly && !readOnly;
}

/// Linked activities stay read-only and cannot be marked for delete.
bool activityCanSelectForDelete({
  required bool canChange,
  required bool linked,
}) {
  return canChange && !linked;
}

String deleteActivitiesConfirmText(int count) {
  if (count == 1) return 'Delete 1 activity?';
  return 'Delete $count activities?';
}

/// Card body. [onEdit] opens the activity form. Child controls keep their own taps.
class ItineraryCardBody extends StatelessWidget {
  final VoidCallback? onEdit;
  final Widget child;

  const ItineraryCardBody({super.key, required this.onEdit, required this.child});

  @override
  Widget build(BuildContext context) {
    final edit = onEdit;
    if (edit == null) return child;
    return InkWell(onTap: edit, child: child);
  }
}

/// Drag handle, type icon, and activity name. The icon stays left of the name.
class ItineraryActivityHeading extends StatelessWidget {
  final int? dragIndex;
  final IconData icon;
  final String name;
  final String iconTooltip;
  final bool narrow;

  const ItineraryActivityHeading({
    super.key,
    required this.dragIndex,
    required this.icon,
    required this.name,
    required this.iconTooltip,
    required this.narrow,
  });

  @override
  Widget build(BuildContext context) {
    final title = Text(
      name,
      maxLines: narrow ? null : 1,
      overflow: narrow ? null : TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
    );
    return Row(
      children: [
        if (dragIndex != null) ...[
          ItineraryDragHandle(index: dragIndex!),
          const SizedBox(width: 8),
        ],
        Tooltip(
          message: iconTooltip,
          child: Icon(icon, size: 24),
        ),
        const SizedBox(width: 8),
        Expanded(child: title),
      ],
    );
  }
}

/// Reorder handle. A still tap is not a drag, so this claims that tap and the
/// card body does not open the activity for edit.
class ItineraryDragHandle extends StatelessWidget {
  final int index;

  const ItineraryDragHandle({super.key, required this.index});

  @override
  Widget build(BuildContext context) {
    return ReorderableDragStartListener(
      index: index,
      child: GestureDetector(
        onTap: () {},
        behavior: HitTestBehavior.opaque,
        child: const Tooltip(
          message: 'Reorder activity',
          child: Icon(Icons.drag_handle),
        ),
      ),
    );
  }
}

class _ActivityLinkShortcut extends StatelessWidget {
  final String label;
  final String url;

  const _ActivityLinkShortcut({required this.label, required this.url});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: Theme.of(context).colorScheme.primary,
      decoration: TextDecoration.underline,
    );
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(
            text: 'Link: ',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () => _openActivityLink(url),
              behavior: HitTestBehavior.opaque,
              child: Text(label, style: style),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _openActivityLink(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme) return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (error) {
    logger.e('Could not open link: $error');
  }
}

/// Driving directions when the activity has a stored Google Place ID.
/// The maps URL is built on the device from that id. Opening it still needs a maps app.
/// [originStop] adds that stop as the driving origin.
Uri? _activityDirectionsUri(Activity activity, {Activity? originStop}) {
  final placeId = activity.googlePlaceId.trim();
  if (placeId.isEmpty) return null;
  final destination = _directionsPlaceText(activity);
  if (destination.isEmpty) return null;
  final query = <String, String>{
    'api': '1',
    'destination': destination,
    'destination_place_id': placeId,
    'travelmode': 'driving',
  };
  if (originStop != null) {
    final origin = _directionsPlaceText(originStop);
    if (origin.isNotEmpty) {
      query['origin'] = origin;
      final originPlaceId = originStop.googlePlaceId.trim();
      if (originPlaceId.isNotEmpty) query['origin_place_id'] = originPlaceId;
    }
  }
  return Uri.https('www.google.com', '/maps/dir/', query);
}

/// Walking/Cycling opens Google Maps walking directions.
/// Location text is enough. A stored Place ID is included when present.
/// [originStop] adds that earlier place as the walking origin.
Uri? _walkingDirectionsUri(Activity activity, {Activity? originStop}) {
  final placeId = activity.googlePlaceId.trim();
  final location = (activity.location ?? '').trim();
  final destination = location.isNotEmpty ? location : placeId;
  if (destination.isEmpty) return null;
  final query = <String, String>{
    'api': '1',
    'destination': destination,
    'travelmode': 'walking',
  };
  if (placeId.isNotEmpty) query['destination_place_id'] = placeId;
  if (originStop != null) {
    final origin = walkingOriginPlace(originStop);
    if (origin != null) {
      query['origin'] = origin.text;
      if (origin.placeId.isNotEmpty) query['origin_place_id'] = origin.placeId;
    }
  }
  return Uri.https('www.google.com', '/maps/dir/', query);
}

String _endpointMapsText(String? text, String placeId) {
  final name = (text ?? '').trim();
  if (name.isNotEmpty) return name;
  return placeId.trim();
}

/// Google Maps search for one Ferry or Train endpoint.
Uri _googleMapsPlaceUri({required String query, required String placeId}) {
  final params = <String, String>{
    'api': '1',
    'query': query,
  };
  final id = placeId.trim();
  if (id.isNotEmpty) params['query_place_id'] = id;
  return Uri.https('www.google.com', '/maps/search/', params);
}

/// Ferry and Train open Google Maps. Both endpoints become transit
/// directions. One endpoint opens that place. Null when neither side has a
/// usable location.
Uri? _endpointPairMapsUri(Activity activity) {
  final originId = activity.originGooglePlaceId.trim();
  final destinationId = activity.destinationGooglePlaceId.trim();
  final origin = _endpointMapsText(activity.origin, originId);
  final destination = _endpointMapsText(activity.destination, destinationId);
  if (origin.isNotEmpty && destination.isNotEmpty) {
    final query = <String, String>{
      'api': '1',
      'origin': origin,
      'destination': destination,
      'travelmode': 'transit',
    };
    if (originId.isNotEmpty) query['origin_place_id'] = originId;
    if (destinationId.isNotEmpty) {
      query['destination_place_id'] = destinationId;
    }
    return Uri.https('www.google.com', '/maps/dir/', query);
  }
  if (destination.isNotEmpty) {
    return _googleMapsPlaceUri(query: destination, placeId: destinationId);
  }
  if (origin.isNotEmpty) {
    return _googleMapsPlaceUri(query: origin, placeId: originId);
  }
  return null;
}

/// Shuttle opens Google driving directions from origin to destination.
/// Place IDs are included when stored. Text-only ends still open directions.
/// A Shuttle with neither end falls back to the stored location Place ID.
Uri? _shuttleMapsUri(Activity activity) {
  final originId = activity.originGooglePlaceId.trim();
  final destinationId = activity.destinationGooglePlaceId.trim();
  final origin = _endpointMapsText(activity.origin, originId);
  final destination = _endpointMapsText(activity.destination, destinationId);
  if (origin.isNotEmpty && destination.isNotEmpty) {
    final query = <String, String>{
      'api': '1',
      'origin': origin,
      'destination': destination,
      'travelmode': 'driving',
    };
    if (originId.isNotEmpty) query['origin_place_id'] = originId;
    if (destinationId.isNotEmpty) {
      query['destination_place_id'] = destinationId;
    }
    return Uri.https('www.google.com', '/maps/dir/', query);
  }
  final place = destination.isNotEmpty ? destination : origin;
  final placeId = destination.isNotEmpty ? destinationId : originId;
  if (place.isEmpty) return _activityDirectionsUri(activity);
  final query = <String, String>{
    'api': '1',
    'destination': place,
    'travelmode': 'driving',
  };
  if (placeId.isNotEmpty) query['destination_place_id'] = placeId;
  return Uri.https('www.google.com', '/maps/dir/', query);
}

/// Map icon target. Ferry and Train open Google Maps directions or a
/// place. Shuttle opens driving directions. Walking/Cycling opens walking
/// directions. Other types stay on driving directions. Boating does not
/// use this URI.
Uri? activityMapIconUri(
  Activity activity, {
  String boatNavigation = boatNavigationDefault,
  Activity? originStop,
}) {
  final type = _storedTypeKey(_activityStoredType(activity));
  if (type == 'boating') {
    return boatNavigationUri(
      service: boatNavigation,
      googlePlaceId: activity.googlePlaceId,
      location: activity.location ?? '',
    );
  }
  if (type == 'ferry' || type == 'train') {
    return _endpointPairMapsUri(activity);
  }
  if (type == 'shuttle') {
    return _shuttleMapsUri(activity);
  }
  if (type == 'walking_or_cycling') {
    return _walkingDirectionsUri(activity, originStop: originStop);
  }
  return _activityDirectionsUri(activity, originStop: originStop);
}

class _PlusArrowIcon extends StatelessWidget {
  final bool up;

  const _PlusArrowIcon({required this.up});

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.add, size: 18, color: color),
        Icon(
          up ? Icons.arrow_upward : Icons.arrow_downward,
          size: 18,
          color: color,
        ),
      ],
    );
  }
}

List<String> _locationZones(List<Activity> activities, String planZone) {
  return [
    for (final activity in activities)
      activityLocationTimeZone(activity, planZone),
  ];
}

List<String?> _dayHeaders(
  List<Activity> activities,
  List<_ShownActivityTimes> times,
  String planZone,
) {
  return planItineraryDayHeaders(
    [for (final time in times) time.start],
    planTimeZone: planZone,
    locationTimeZones: _locationZones(activities, planZone),
  );
}

List<PlanItineraryDay> _daySpan(
  List<Activity> activities,
  List<_ShownActivityTimes> times,
  String planZone,
) {
  return planItinerarySpan(
    starts: [for (final time in times) time.start],
    ends: [for (final time in times) time.end ?? time.start],
    planTimeZone: planZone,
    locationTimeZones: _locationZones(activities, planZone),
  );
}

List<List<int>> _dayIndexes(
  List<Activity> activities,
  List<_ShownActivityTimes> times,
  List<PlanItineraryDay> days,
  String planZone,
) {
  return planItineraryDayIndexes(
    starts: [for (final time in times) time.start],
    days: days,
    planTimeZone: planZone,
    locationTimeZones: _locationZones(activities, planZone),
  );
}

/// Itinerary order for the plan detail list. Compares the stored UTC start
/// instant, so the order does not depend on the device time zone. An activity
/// with no start sorts after one that has a start. Equal starts keep their
/// current order. Own rows and linked rows share this list.
List<Activity> activitiesByUtcStart(List<Activity> activities) {
  final indexed = <({Activity activity, int index})>[
    for (var index = 0; index < activities.length; index++)
      (activity: activities[index], index: index),
  ];
  indexed.sort((a, b) {
    final byStart = _compareUtcStart(a.activity.startTime, b.activity.startTime);
    if (byStart != 0) return byStart;
    return a.index.compareTo(b.index);
  });
  return [for (final item in indexed) item.activity];
}

int _compareUtcStart(DateTime? left, DateTime? right) {
  if (left == null && right == null) return 0;
  if (left == null) return 1;
  if (right == null) return -1;
  return left.toUtc().compareTo(right.toUtc());
}

/// Search places text after an airline notice is applied to a flight leg.
/// Only the departure is used. Null means leave the current text unchanged.
String? placeSearchTextFromNoticeLeg({
  required String origin,
  required String destination,
}) {
  final departure = origin.trim();
  if (departure.isEmpty) return null;
  return departure;
}

/// Departure for Search places when a flight form opens.
/// An empty departure leaves the location text in place.
String? _noticePlaceSearch(Activity? activity) {
  if (activity == null || activity.legs.isEmpty) return null;
  if (_storedActivityType(activity) != 'flight') return null;
  final leg = activity.legs.first;
  return placeSearchTextFromNoticeLeg(
    origin: leg.origin,
    destination: leg.destination,
  );
}

int? _wholeMinutes(String text) {
  final trimmed = text.trim();
  if (!RegExp(r'^\d+$').hasMatch(trimmed)) return null;
  return int.tryParse(trimmed);
}

class _UtcDateTimePicker extends StatelessWidget {
  final String id;
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final VoidCallback? onClear;
  final String? zone;
  final ValueChanged<String>? onZoneChanged;
  final bool enabled;
  final bool showDaylightLabel;
  final bool useStartPanel;
  final String planTimeZone;
  final DateTime? aboveInstant;
  final DateTime? fallbackStart;
  final String hint;
  final String tooltip;
  final String zoneTooltip;
  final String timeFormat;
  final bool compact;

  const _UtcDateTimePicker({
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint = '',
    this.tooltip = '',
    this.zoneTooltip = '',
    this.onClear,
    this.zone,
    this.onZoneChanged,
    this.enabled = true,
    this.showDaylightLabel = false,
    this.useStartPanel = false,
    this.planTimeZone = '',
    this.aboveInstant,
    this.fallbackStart,
    this.timeFormat = '24',
    this.compact = false,
  });

  Future<void> _openPicker(BuildContext context) async {
    final next = useStartPanel
        ? await _pickStartTime(
            context,
            label: label,
            instant: value,
            zone: zone,
            planTimeZone: planTimeZone,
            aboveInstant: aboveInstant,
            fallbackStart: fallbackStart,
          )
        : await _pickDateAndTime(
            context,
            label: label,
            instant: value,
            zone: zone,
          );
    if (next == null || !context.mounted) return;
    onChanged(next);
  }

  String _zoneAbbrev(DateTime instant, String named) {
    final abbr = clockInZone(instant, named).abbreviation.trim();
    if (abbr.isEmpty) return named;
    return abbr;
  }

  /// Clock, zone, and clear for a flight-leg row. The clock and the zone
  /// abbreviation are 14px. The zone box fits that abbreviation beside the icon.
  Widget _buildCompact(BuildContext context) {
    final instant = value;
    final selectedZone = zone;
    final changeZone = onZoneChanged;
    final zoneAnchor = instant ?? DateTime.now().toUtc();
    final zoneChoices = selectedZone == null
        ? const <String>[]
        : activityZoneOptions(selectedZone);
    final canPick = enabled;
    final color = canPick
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).disabledColor;
    final clock = instant == null
        ? 'Set time'
        : _dateTimeButtonLabel(
            instant,
            selectedZone,
            showDaylightLabel: showDaylightLabel,
            timeFormat: timeFormat,
            planTimeZone: planTimeZone,
          );
    final help = hint.isNotEmpty ? hint : tooltip;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: canPick
                ? Theme.of(context).colorScheme.onSurface
                : Theme.of(context).disabledColor,
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: _fieldTooltip(
                help,
                InkWell(
                  onTap: canPick ? () => _openPicker(context) : null,
                  child: Text(
                    clock,
                    key: ValueKey('$id-clock'),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, letterSpacing: 0, color: color),
                  ),
                ),
              ),
            ),
            if (canPick && onClear != null && instant != null)
              Tooltip(
                message: 'Clear',
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: InkWell(
                    onTap: onClear,
                    child: const Icon(Icons.close, size: 12),
                  ),
                ),
              ),
            if (selectedZone != null && changeZone != null) ...[
              const SizedBox(width: 2),
              SizedBox(
                width: 72,
                child: _fieldTooltip(
                  zoneTooltip,
                  DropdownButton<String>(
                    key: ValueKey('$id|$selectedZone'),
                    value: zoneChoices.contains(selectedZone)
                        ? selectedZone
                        : zoneChoices.first,
                    isDense: true,
                    isExpanded: true,
                    iconSize: 12,
                    padding: EdgeInsets.zero,
                    underline: const SizedBox.shrink(),
                    style: TextStyle(
                      fontSize: 14,
                      letterSpacing: 0,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                    items: [
                      for (final choice in zoneChoices)
                        DropdownMenuItem(
                          value: choice,
                          child: Text(choice, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    selectedItemBuilder: (context) => [
                      for (final choice in zoneChoices)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            _zoneAbbrev(zoneAnchor, choice),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, letterSpacing: 0),
                          ),
                        ),
                    ],
                    onChanged: enabled
                        ? (next) {
                            if (next == null) return;
                            changeZone(next);
                          }
                        : null,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (compact) return _buildCompact(context);
    final instant = value;
    final selectedZone = zone;
    final changeZone = onZoneChanged;
    final zoneAnchor = instant ?? DateTime.now().toUtc();
    final zoneChoices = selectedZone == null
        ? const <String>[]
        : activityZoneOptions(selectedZone);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _fieldTooltip(tooltip, Text(label))),
              if (hint.isNotEmpty) _FieldHint(hint),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _fieldTooltip(
                tooltip,
                OutlinedButton(
                  onPressed: enabled ? () => _openPicker(context) : null,
                  child: Text(
                    _dateTimeButtonLabel(
                      instant,
                      selectedZone,
                      showDaylightLabel: showDaylightLabel,
                      timeFormat: timeFormat,
                      planTimeZone: planTimeZone,
                    ),
                  ),
                ),
              ),
              if (enabled && onClear != null && instant != null)
                OutlinedButton(onPressed: onClear, child: const Text('Clear')),
            ],
          ),
          if (selectedZone != null && changeZone != null) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _fieldTooltip(
                    zoneTooltip,
                    DropdownButtonFormField<String>(
                      key: ValueKey('$id|$selectedZone'),
                      initialValue: selectedZone,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Time zone'),
                      selectedItemBuilder: (context) => [
                        for (final choice in zoneChoices)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              zoneDaylightLabel(zoneAnchor, choice),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      items: [
                        for (final choice in zoneChoices)
                          DropdownMenuItem(value: choice, child: Text(choice)),
                      ],
                      onChanged: enabled
                          ? (next) {
                              if (next == null) return;
                              changeZone(next);
                            }
                          : null,
                    ),
                  ),
                ),
                if (hint.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(left: 4, top: 8),
                    child: _FieldHint(
                      'The time zone for this clock. The saved time stays in UTC.',
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PinnedItineraryBar extends SliverPersistentHeaderDelegate {
  final double extent;
  final Widget child;

  _PinnedItineraryBar({required this.extent, required this.child});

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      elevation: overlapsContent ? 1 : 0,
      child: child,
    );
  }

  @override
  bool shouldRebuild(_PinnedItineraryBar oldDelegate) {
    return extent != oldDelegate.extent || child != oldDelegate.child;
  }
}

/// Room name under a day header. The left inset keeps it under the day.
class ItineraryRoomHeader extends StatelessWidget {
  final String label;

  const ItineraryRoomHeader({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, top: 4, bottom: 4),
      child: Text(
        label,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class PlanDetailScreen extends StatefulWidget {
  final Plan plan;

  const PlanDetailScreen({super.key, required this.plan});

  @override
  State<PlanDetailScreen> createState() => _PlanDetailScreenState();
}

class _PlanDetailScreenState extends State<PlanDetailScreen> {
  bool _loaded = false;
  int? _status;
  String? _offlineName;
  String? _offlineTimeZone;
  final Set<String> _reactionBusy = <String>{};
  late Plan _plan;
  Plan? _linkedSource;
  List<PlanMember> _linkedPlanners = const [];
  int? _itineraryDay;
  String? _roomFilter;
  bool _selecting = false;
  bool _deletingSelection = false;
  final Set<String> _selectedIds = <String>{};
  bool _presenceStarted = false;
  PlanPresenceConnection? _presence;
  List<PlanViewer> _viewers = const [];
  String? _selfId;

  @override
  void initState() {
    super.initState();
    _plan = widget.plan;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _selectedIds.clear();
    _selecting = false;
    _presence?.close();
    _presence = null;
    super.dispose();
  }

  void _clearSelection() {
    _selecting = false;
    _deletingSelection = false;
    _selectedIds.clear();
  }

  void _beginSelect(Activity activity) {
    final activityId = activity.id;
    if (activityId == null || activityId.isEmpty || activity.linked) return;
    setState(() {
      _selecting = true;
      _selectedIds.add(activityId);
    });
  }

  void _toggleSelect(Activity activity) {
    final activityId = activity.id;
    if (activityId == null || activityId.isEmpty || activity.linked) return;
    setState(() {
      if (!_selectedIds.add(activityId)) _selectedIds.remove(activityId);
    });
  }

  Future<void> _deleteSelection() async {
    if (_deletingSelection || _selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete activities'),
        content: Text(deleteActivitiesConfirmText(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _deletingSelection = true);
    final result = await planProvider.deleteActivities(
      planId: widget.plan.id,
      activityIds: _selectedIds.toList(),
      token: userProvider.token,
    );
    if (!mounted) return;
    setState(() => _deletingSelection = false);
    if (result.status == 401) {
      await _endSession(
        userProvider,
        planProvider,
        Navigator.of(context),
      );
      return;
    }
    if (result.status == 403) {
      messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: planProvider.writeMessage ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      return;
    }
    if (result.status != 200) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete activities')),
      );
      return;
    }
    setState(_clearSelection);
    if (result.skippedLinked) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Linked activities were not deleted.')),
      );
    }
  }

  void _startPresence(String? token) {
    if (_presenceStarted) return;
    if (token == null || token.isEmpty) return;
    _presenceStarted = true;
    _selfId = userIdFromToken(token);
    final connection = PlanPresenceConnection(
      onUsers: (users) {
        if (!mounted) return;
        setState(() => _viewers = users);
      },
      onReaction: (event) {
        if (!mounted) return;
        Provider.of<PlanProvider>(context, listen: false).applyRemoteReaction(
          activityId: event.activityId,
          counts: event.counts,
          type: event.type,
          userId: event.userId,
          voted: event.voted,
          currentUserId: _selfId,
        );
      },
    );
    _presence = connection;
    connection.connect(
      baseUrl: backendBaseUrl,
      token: token,
      planId: widget.plan.id,
    );
  }

  Future<void> _ensureAirlines() async {
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final plans = Provider.of<PlanProvider>(context, listen: false);
    await airlineCatalog.ensureLoaded(
      token: token,
      fetch: (version) => plans.fetchAirlines(token, version: version),
    );
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    _startPresence(userProvider.token);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    _ensureAirlines();
    await userProvider.loadPlanAccess();
    if (!mounted) return;
    final status = await planProvider.fetchPlan(
      widget.plan.id,
      userProvider.token,
    );
    if (!mounted) return;
    if (status == 401) {
      setState(() {
        _loaded = true;
        _status = status;
        _offlineName = null;
        _offlineTimeZone = null;
      });
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (status == null) {
      final snapshot = await itineraryCache.read(widget.plan.id);
      if (!mounted) return;
      if (snapshot != null) {
        planProvider.showSavedItinerary(snapshot.toActivities());
        setState(() {
          _loaded = true;
          _status = 200;
          _offlineName = snapshot.name;
          _offlineTimeZone = snapshot.timeZone;
        });
        return;
      }
    }
    if (status != 200) {
      setState(() {
        _loaded = true;
        _status = status;
        _offlineName = null;
        _offlineTimeZone = null;
      });
      return;
    }
    final saved = await _storeOpenPlan(planProvider, userProvider.token);
    if (!mounted) return;
    if (saved == 401) {
      setState(() {
        _loaded = true;
        _status = status;
        _offlineName = null;
        _offlineTimeZone = null;
      });
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (saved == 200) {
      await itineraryCache.save(
        captureItinerary(
          plan: _plan,
          activities: planProvider.itineraryActivities,
        ),
      );
    }
    final linked = await _readLinkedPlan(planProvider, userProvider.token);
    if (!mounted) return;
    if (linked == 401) {
      setState(() {
        _loaded = true;
        _status = status;
        _offlineName = null;
        _offlineTimeZone = null;
      });
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    setState(() {
      _loaded = true;
      _status = status;
      _offlineName = null;
      _offlineTimeZone = null;
    });
  }

  /// GET /api/plans/:planId stores sourcePlanId from the saved plan.
  /// Returns 401 when the session ends. A missing plan leaves the saved id.
  Future<int?> _storeOpenPlan(PlanProvider planProvider, String? token) async {
    final read = await planProvider.readPlan(
      planId: widget.plan.id,
      token: token,
    );
    if (read.status == 401) return 401;
    final fresh = read.plan;
    if (fresh == null) return read.status;
    _plan = planProvider.storeReturnedPlan(fresh);
    return 200;
  }

  /// Source id from the open plan. The plan passed in at creation wins when the
  /// list copy has not kept the id from the 201 body.
  String _linkedSourceId(PlanProvider planProvider) {
    final shown = _shownPlan(planProvider).sourcePlanId.trim();
    if (shown.isNotEmpty) return shown;
    final opened = widget.plan.sourcePlanId.trim();
    if (opened.isNotEmpty) return opened;
    return _plan.sourcePlanId.trim();
  }

  /// Loads the source plan and its members. Returns 401 when the session ends.
  /// People come from the source plan, not this plan.
  Future<int?> _readLinkedPlan(PlanProvider planProvider, String? token) async {
    final sourceId = _linkedSourceId(planProvider);
    if (sourceId.isEmpty) {
      _linkedSource = null;
      _linkedPlanners = const [];
      return 200;
    }
    final listed = await planProvider.readPlan(
      planId: sourceId,
      token: token,
    );
    if (listed.status == 401) return 401;
    final source = listed.plan;
    if (source == null) {
      _linkedSource = null;
      _linkedPlanners = const [];
      return listed.status;
    }
    final members = await planProvider.readPlanMembers(
      planId: sourceId,
      token: token,
    );
    if (members.status == 401) return 401;
    _linkedSource = source;
    _linkedPlanners = members.status == 200
        ? linkedPlanPlanners(members.members)
        : const [];
    return members.status;
  }

  Future<void> _endSession(
    UserProvider userProvider,
    PlanProvider planProvider,
    NavigatorState navigator,
  ) async {
    planProvider.clearPlans();
    await userProvider.logout();
    if (!mounted) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LoginScreen()),
      (route) => false,
    );
  }

  DateTime? _insertAnchorAbove(int index, Activity selected) {
    if (index <= 0) return selected.startTime;
    final activities =
        Provider.of<PlanProvider>(context, listen: false).itineraryActivities;
    if (index > activities.length) return null;
    final above = activities[index - 1];
    return above.endTime ?? above.startTime;
  }

  /// Index in the loaded itinerary, which insert and the back-to-back chain use.
  /// The drawn list is sorted by start, so a row's on-screen index is not this.
  int _storedItineraryIndex(Activity activity) {
    final activities =
        Provider.of<PlanProvider>(context, listen: false).itineraryActivities;
    final id = activity.id;
    if (id != null && id.isNotEmpty) {
      final index = activities.indexWhere((item) => item.id == id);
      if (index >= 0) return index;
    }
    return activities.indexOf(activity);
  }

  Future<void> _addActivity({
    String? insertAfter,
    String? insertBefore,
    int? insertIndex,
    DateTime? initialStart,
    DateTime? initialEnd,
    DateTime? aboveInstant,
    String? priorEndZone,
    bool useDefaultStart = true,
  }) async {
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final rows = planProvider.itineraryActivities;
    final planZone = _shownPlan(planProvider).timeZone;
    final previousStart = useDefaultStart ? _defaultActivityStart(rows) : null;
    final openingStart = useDefaultStart
        ? (previousStart ??
            defaultChainStart(
              existingStarts: const [],
              planTimeZone: planZone,
            ))
        : initialStart;
    final openingAbove = useDefaultStart ? previousStart : aboveInstant;
    final fallbackStart = defaultChainStart(
      existingStarts: [
        for (final row in rows) row.startTime ?? row.endTime,
      ],
      planTimeZone: planZone,
    );
    final openingEnd = useDefaultStart
        ? (previousStart == null ? openingStart : null)
        : (initialEnd ?? initialStart);
    var openingPrior = priorEndZone?.trim() ?? '';
    if (useDefaultStart && rows.isNotEmpty) {
      openingPrior = _activityEndZone(rows.last, planZone);
    }
    Activity? predecessor;
    if (insertAfter != null && insertAfter.isNotEmpty) {
      for (final row in rows) {
        if (row.id == insertAfter) {
          predecessor = row;
          break;
        }
      }
    } else if (insertBefore != null && insertBefore.isNotEmpty) {
      final index = rows.indexWhere((row) => row.id == insertBefore);
      if (index > 0) predecessor = rows[index - 1];
    } else if (rows.isNotEmpty) {
      predecessor = rows.last;
    }
    final priorPlaceId = (predecessor?.destinationGooglePlaceId ?? '').trim();
    final priorPlaceName = priorPlaceId.isEmpty
        ? ''
        : (predecessor?.destination ?? '').trim();
    final draft = await Navigator.of(context).push<_ActivityFields>(
      MaterialPageRoute(
        builder: (context) => ActivityFormDialog(
          title: 'Edit Activity',
          actionLabel: 'Add',
          planId: widget.plan.id,
          planTimeZone: _shownPlan(planProvider).timeZone,
          planDestination: _shownPlan(planProvider).destination,
          eventPlan: isEventPlan(_shownPlan(planProvider).type),
          roomLabel: _shownPlan(planProvider).roomLabel,
          detailsRichText: _shownPlan(planProvider).detailsRichText,
          timeFormat: _shownPlan(planProvider).timeFormat,
          initialStart: openingStart,
          initialEnd: openingEnd,
          aboveInstant: openingAbove,
          fallbackStart: fallbackStart,
          priorEndZone: openingPrior.isEmpty ? null : openingPrior,
          priorDestinationPlaceId: priorPlaceId,
          priorDestinationName: priorPlaceName,
        ),
      ),
    );
    if (draft == null || !mounted) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final status = await planProvider.createActivity(
      planId: widget.plan.id,
      name: draft.name,
      type: draft.type,
      startTime: draft.start!,
      endTime: draft.end!,
      timeZone: draft.timeZone,
      startTimeZone: draft.startTimeZone,
      endTimeZone: draft.endTimeZone,
      location: draft.location,
      googlePlaceId: draft.googlePlaceId,
      details: draft.details,
      bookingReference: draft.bookingReference,
      cost: draft.cost,
      costType: draft.costType,
      gate: draft.gate,
      baggageClaim: draft.baggageClaim,
      roomNumber: draft.roomNumber,
      ignoreOverlaps: draft.ignoreOverlaps,
      origin: draft.origin,
      originGooglePlaceId: draft.originGooglePlaceId,
      originCountry: draft.originCountry,
      destination: draft.destination,
      destinationGooglePlaceId: draft.destinationGooglePlaceId,
      originTimeZone: draft.originTimeZone,
      destinationTimeZone: draft.destinationTimeZone,
      durationMinutes: draft.durationMinutes,
      legs: draft.legs,
      includeRoomName: draft.roomName != null,
      roomName: draft.roomName ?? '',
      serviceProvider: draft.serviceProvider,
      urlLinks: draft.urlLinks,
      insertAfter: insertAfter,
      insertBefore: insertBefore,
      insertIndex: insertIndex,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (status == 401) {
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (status == 403) {
      messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
      return;
    }
    if (status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: planProvider.writeMessage ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      return;
    }
    if (status != 201) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not add activity')),
      );
    }
  }

  bool _trialReadOnly(PlanProvider planProvider) {
    return _shownPlan(planProvider).trialReadOnly;
  }

  Plan _shownPlan(PlanProvider planProvider) {
    Plan shown = _plan;
    for (final plan in planProvider.plans) {
      if (plan.id == widget.plan.id) {
        shown = plan;
        break;
      }
    }
    final savedName = _offlineName;
    final savedZone = _offlineTimeZone;
    if (savedName == null || savedZone == null) return shown;
    return shown.withSavedHeader(name: savedName, timeZone: savedZone);
  }

  Future<void> _openAttachments(Activity activity) async {
    final activityId = activity.id;
    if (activityId == null || activityId.isEmpty) return;
    final name = activity.name.trim();
    await showDialog<void>(
      context: context,
      builder: (context) {
        final available = MediaQuery.sizeOf(context).width - 80;
        final width = available < 440
            ? (available < 0 ? 0.0 : available)
            : 440.0;
        return AlertDialog(
          title: Text(name.isEmpty ? 'Attachments' : name),
          content: SizedBox(
            width: width,
            child: ActivityAttachmentsSection(
              activityId: activityId,
              planId: widget.plan.id,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openActivityEdit(
    Activity activity, {
    bool readOnly = false,
  }) async {
    final activityId = activity.id;
    if (activityId == null || activityId.isEmpty) return;
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final activities = planProvider.itineraryActivities;
    final index = activities.indexWhere((item) => item.id == activityId);
    DateTime? chainStart;
    if (index > 0 && activity.startTime == null) {
      chainStart = _shownActivityTimes(activities)[index].start;
    }
    final drawn = activitiesByUtcStart(activities);
    final drawnIndex = drawn.indexWhere((item) => item.id == activityId);
    DateTime? aboveInstant;
    if (drawnIndex > 0) {
      final prior = drawn[drawnIndex - 1];
      aboveInstant = prior.endTime ?? prior.startTime;
    }
    if (!readOnly) _presence?.editing(widget.plan.id, activityId);
    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => ActivityFormDialog(
            title: readOnly ? 'Activity' : 'Edit Activity',
            actionLabel: 'Save',
            readOnly: readOnly,
            activity: activity,
            planId: widget.plan.id,
            planTimeZone: _shownPlan(planProvider).timeZone,
            planDestination: _shownPlan(planProvider).destination,
            eventPlan: isEventPlan(_shownPlan(planProvider).type),
            roomLabel: _shownPlan(planProvider).roomLabel,
            detailsRichText: _shownPlan(planProvider).detailsRichText,
            timeFormat: _shownPlan(planProvider).timeFormat,
            chainStart: chainStart,
            aboveInstant: aboveInstant,
            fallbackStart: defaultChainStart(
              existingStarts: [
                for (final row in activities) row.startTime ?? row.endTime,
              ],
              planTimeZone: _shownPlan(planProvider).timeZone,
            ),
          ),
        ),
      );
    } finally {
      if (!readOnly) _presence?.idle(widget.plan.id);
    }
  }

  bool _applyingOrder = false;

  Future<void> _reorderActivities(int oldIndex, int newIndex) async {
    if (_applyingOrder) return;
    if (oldIndex == newIndex) return;
    final ordered = activitiesByUtcStart(
      Provider.of<PlanProvider>(context, listen: false).itineraryActivities,
    );
    if (oldIndex < 0 || oldIndex >= ordered.length || newIndex < 0 || newIndex >= ordered.length) {
      return;
    }
    final moved = ordered.removeAt(oldIndex);
    if (moved.linked) return;
    ordered.insert(newIndex, moved);
    await _persistActivityOrder(ordered, moved);
  }

  /// Reorders only the activities in [slots]. Other positions stay put.
  Future<void> _reorderWithinSlots(List<int> slots, int oldLocal, int newLocal) async {
    if (_applyingOrder) return;
    if (oldLocal == newLocal) return;
    final ordered = activitiesByUtcStart(
      Provider.of<PlanProvider>(context, listen: false).itineraryActivities,
    );
    if (oldLocal < 0 || oldLocal >= slots.length || newLocal < 0 || newLocal >= slots.length) {
      return;
    }
    for (final slot in slots) {
      if (slot < 0 || slot >= ordered.length) return;
    }
    final values = [for (final slot in slots) ordered[slot]];
    final moved = values.removeAt(oldLocal);
    if (moved.linked) return;
    values.insert(newLocal, moved);
    for (var index = 0; index < slots.length; index++) {
      ordered[slots[index]] = values[index];
    }
    await _persistActivityOrder(ordered, moved);
  }

  Future<void> _persistActivityOrder(List<Activity> ordered, Activity moved) async {
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final activityId = moved.id;
    if (activityId == null || activityId.isEmpty) return;
    final activityIds = <String>[];
    for (final activity in ordered) {
      final id = activity.id;
      if (id == null || id.isEmpty) return;
      activityIds.add(id);
    }
    _applyingOrder = true;
    try {
      final status = await planProvider.moveActivity(
        planId: widget.plan.id,
        activityId: activityId,
        activityIds: activityIds,
        token: userProvider.token,
      );
      if (!mounted) return;
      if (status == 401) {
        await _endSession(userProvider, planProvider, navigator);
        return;
      }
      if (status == 403) {
        messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
        return;
      }
      if (status != 200) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not move activity')),
        );
      }
    } finally {
      _applyingOrder = false;
    }
  }

  Future<Uint8List?> _titleImageBytes(String planId, String? token) async {
    if (planTitleImageCache.has(planId)) {
      return planTitleImageCache.read(planId);
    }
    final result = await fetchPlanTitleImage(token, planId);
    if (result.status == 200 &&
        result.bytes != null &&
        result.bytes!.isNotEmpty) {
      planTitleImageCache.write(planId, result.bytes);
      return result.bytes;
    }
    if (result.status == 404) planTitleImageCache.write(planId, null);
    return null;
  }

  Future<void> _printPlan(Plan plan) async {
    final options = await showDialog<_PrintPlanOptions>(
      context: context,
      builder: (context) => const _PrintOrientationDialog(),
    );
    if (options == null || !mounted) return;
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final activities = planProvider.itineraryActivities;
    var progressShown = false;
    if (options.includeMaps) {
      progressShown = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CircularProgressIndicator()),
      );
    }
    try {
      final mapsByPlace = <String, Uint8List>{};
      final flightMaps = <String, Uint8List>{};
      if (options.includeMaps) {
        for (final activity in activities) {
          final flightStops = flightPathStops(activity);
          final stops = flightStops.length >= 2
              ? flightStops
              : placePairPathStops(activity);
          final activityId = activity.id?.trim() ?? '';
          if (stops.length >= 2 && activityId.isNotEmpty) {
            final result = await planProvider.fetchPlanFlightMap(
              planId: plan.id,
              stops: [for (final stop in stops) stop.token],
              token: userProvider.token,
            );
            if (!mounted) return;
            if (result.status == 401 || result.status == 403) {
              logger.w('Flight map GET status ${result.status}');
            }
            if (result.status == 401) {
              if (progressShown) navigator.pop();
              await _endSession(userProvider, planProvider, navigator);
              return;
            }
            final image = result.bytes;
            if (image != null && image.isNotEmpty) {
              flightMaps[activityId] = image;
              continue;
            }
          }
          final placeId = activity.googlePlaceId.trim();
          if (placeId.isEmpty || mapsByPlace.containsKey(placeId)) continue;
          final result = await planProvider.fetchPlanPlaceMap(
            planId: plan.id,
            placeId: placeId,
            token: userProvider.token,
          );
          if (!mounted) return;
          if (result.status == 401 || result.status == 403) {
            logger.w('Place map GET status ${result.status}');
          }
          if (result.status == 401) {
            if (progressShown) navigator.pop();
            await _endSession(userProvider, planProvider, navigator);
            return;
          }
          final image = result.bytes;
          if (image != null && image.isNotEmpty) {
            mapsByPlace[placeId] = image;
          }
        }
      }
      final storedRole = planProvider.viewerStoredRole(
        plan.id,
        userProvider.currentUserId,
      );
      final hiddenFields = _guestHiddenFields(plan, storedRole);
      final eventPlan = isEventPlan(plan.type);
      final List<PlanPdfRow> rows;
      if (eventPlan) {
        rows = _eventPdfRows(
          activities: activitiesByUtcStart(activities),
          planZone: plan.timeZone,
          roomLabel: plan.roomLabel,
          hiddenFields: hiddenFields,
          mapsByPlace: mapsByPlace,
          flightMaps: flightMaps,
          detailsRichText: plan.detailsRichText,
          timeFormat: plan.timeFormat,
        );
      } else {
        final ordered = activitiesByUtcStart(activities);
        final shownTimes = _shownActivityTimes(ordered);
        final dayHeaders = _dayHeaders(ordered, shownTimes, plan.timeZone);
        rows = <PlanPdfRow>[
          for (var index = 0; index < ordered.length; index++)
            _pdfActivityRow(
              ordered[index],
              shownTimes[index],
              dayHeaders[index],
              plan.timeZone,
              hiddenFields: hiddenFields,
              map: _pdfMapArt(ordered[index], mapsByPlace, flightMaps),
              detailsRichText: plan.detailsRichText,
              timeFormat: plan.timeFormat,
            ),
        ];
      }
      final bytes = await buildPlanPdf(
        name: plan.name,
        destination: plan.destination,
        start: formatPlanDate(plan.startDate),
        end: formatPlanDate(plan.endDate),
        rows: rows,
        landscape: options.landscape,
        showDestination: !hiddenFields.contains('destination'),
        titleImage: await _titleImageBytes(plan.id, userProvider.token),
        timeZone: plan.timeZone,
        compactSharedTimes: eventPlan,
        timeFormat: plan.timeFormat,
      );
      if (progressShown && mounted) navigator.pop();
      progressShown = false;
      await Printing.sharePdf(
        bytes: bytes,
        filename: planPdfFilename(plan.name),
      );
    } catch (_) {
      if (progressShown && mounted) navigator.pop();
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not print plan')),
      );
    }
  }

  Future<void> _resortByStartTime() async {
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final status = await planProvider.resortItineraryByStartTime(
      planId: widget.plan.id,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (status == 401) {
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (status == 403) {
      messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
      return;
    }
    if (status != 200) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not re-sort activities')),
      );
    }
  }

  Widget _itineraryDayHeader(String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(
        label,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _itineraryActions({
    required bool showAiEdit,
    required bool showAdd,
    required bool showOptimize,
    required bool showSelect,
    required int? optimizeDay,
    required String? storedRole,
    required bool trialReadOnly,
  }) {
    if (!showAiEdit && !showAdd && !showOptimize && !showSelect) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          if (showAiEdit)
            _fieldTooltip(
              'Propose changes with AI',
              TextButton(
                onPressed: _openAiEdit,
                child: const Text('AI Edit'),
              ),
            ),
          if (showAiEdit)
            _fieldTooltip(
              'Update flights from an airline notice',
              TextButton(
                onPressed: _openAirlineNotice,
                child: const Text('Airline notice'),
              ),
            ),
          if (planDayEntryVisible(
            storedRole: storedRole,
            trialReadOnly: trialReadOnly,
          ))
            _fieldTooltip(
              'Propose a day of activities',
              TextButton(
                onPressed: _openPlanDay,
                child: const Text('Plan a day'),
              ),
            ),
          if (showAdd)
            _fieldTooltip(
              'Add a new activity',
              TextButton(
                onPressed: () => _addActivity(),
                child: const Text('Add Activity'),
              ),
            ),
          if (showSelect && !_selecting)
            _fieldTooltip(
              'Select activities to delete',
              TextButton(
                key: const ValueKey('activity-select-mode'),
                onPressed: () => setState(() => _selecting = true),
                child: const Text('Select'),
              ),
            ),
          if (showOptimize && optimizeDay != null)
            _fieldTooltip(
              'Tighten times on the selected day',
              TextButton(
                onPressed: () => _openOptimizeDay(optimizeDay),
                child: const Text('Optimize Day'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dayFilter({
    required int? selectedDay,
    required List<PlanItineraryDay> daySpan,
  }) {
    String closedLabel(int? day) {
      if (day == null) return 'Day Filter: All';
      for (final item in daySpan) {
        if (item.number == day) return 'Day Filter: ${item.label}';
      }
      return 'Day Filter: Day $day';
    }

    Widget face(String text) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(text, overflow: TextOverflow.ellipsis),
      );
    }

    return DropdownButton<int?>(
      value: selectedDay,
      isExpanded: true,
      selectedItemBuilder: (context) => [
        face(closedLabel(null)),
        for (final day in daySpan) face(closedLabel(day.number)),
      ],
      items: [
        const DropdownMenuItem<int?>(
          value: null,
          child: Text('All'),
        ),
        for (final day in daySpan)
          DropdownMenuItem<int?>(
            value: day.number,
            child: Text(day.label),
          ),
      ],
      onChanged: (value) => setState(() => _itineraryDay = value),
    );
  }

  Widget _roomFilterMenu({
    required String? selectedRoom,
    required List<String> roomNames,
    required String roomLabel,
  }) {
    final noun = displayRoomLabel(roomLabel);
    String closedLabel(String? room) {
      if (room == null) return '$noun: All';
      return '$noun: $room';
    }

    Widget face(String text) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(text, overflow: TextOverflow.ellipsis),
      );
    }

    return DropdownButton<String?>(
      value: selectedRoom,
      isExpanded: true,
      selectedItemBuilder: (context) => [
        face(closedLabel(null)),
        for (final name in roomNames) face(closedLabel(name)),
      ],
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('All'),
        ),
        for (final name in roomNames)
          DropdownMenuItem<String?>(
            value: name,
            child: Text(name),
          ),
      ],
      onChanged: (value) => setState(() => _roomFilter = value),
    );
  }

  Widget _itineraryActivityList({
    required List<Activity> activities,
    required List<_ShownActivityTimes> shownTimes,
    required List<String?> dayHeaders,
    required String planZone,
    required bool canChange,
    required Set<String> hiddenFields,
  }) {
    if (!canChange) {
      return Column(
        children: [
          for (var index = 0; index < activities.length; index++)
            _activityBlock(
              blockKey: ValueKey('guest-$index'),
              activity: activities[index],
              times: shownTimes[index],
              dayHeader: dayHeaders[index],
              planZone: planZone,
              canChange: false,
              hiddenFields: hiddenFields,
            ),
        ],
      );
    }
    return ReorderableListView.builder(
      shrinkWrap: true,
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: activities.length,
      onReorderItem: (oldIndex, newIndex) {
        _reorderActivities(oldIndex, newIndex);
      },
      itemBuilder: (context, index) {
        final activity = activities[index];
        final activityId = activity.id;
        return _activityBlock(
          blockKey: ValueKey(
            activityId == null || activityId.isEmpty
                ? 'activity-$index'
                : activityId,
          ),
          activity: activity,
          times: shownTimes[index],
          dayHeader: dayHeaders[index],
          planZone: planZone,
          canChange: true,
          hiddenFields: hiddenFields,
          dragIndex: index,
        );
      },
    );
  }

  Widget _itineraryDaySection({
    required PlanItineraryDay day,
    required List<int> indexes,
    required List<Activity> activities,
    required List<_ShownActivityTimes> shownTimes,
    required String planZone,
    required bool canChange,
    required Set<String> hiddenFields,
  }) {
    final blocks = <Widget>[
      _itineraryDayHeader(day.label),
    ];
    if (indexes.isEmpty) {
      blocks.add(
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('No activities defined for this day'),
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: blocks,
      );
    }
    if (!canChange) {
      for (final index in indexes) {
        blocks.add(
          _activityBlock(
            blockKey: ValueKey('guest-$index'),
            activity: activities[index],
            times: shownTimes[index],
            dayHeader: null,
            planZone: planZone,
            canChange: false,
            hiddenFields: hiddenFields,
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: blocks,
      );
    }
    blocks.add(
      ReorderableListView.builder(
        key: ValueKey('day-${day.number}'),
        shrinkWrap: true,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        itemCount: indexes.length,
        onReorderItem: (oldIndex, newIndex) {
          _reorderWithinSlots(indexes, oldIndex, newIndex);
        },
        itemBuilder: (context, localIndex) {
          final index = indexes[localIndex];
          final activity = activities[index];
          final activityId = activity.id;
          return _activityBlock(
            blockKey: ValueKey(
              activityId == null || activityId.isEmpty
                  ? 'activity-$index'
                  : activityId,
            ),
            activity: activity,
            times: shownTimes[index],
            dayHeader: null,
            planZone: planZone,
            canChange: true,
            hiddenFields: hiddenFields,
            dragIndex: localIndex,
          );
        },
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }

  List<Widget> _eventItinerary({
    required List<Activity> activities,
    required List<_ShownActivityTimes> shownTimes,
    required List<PlanItineraryDay> daySpan,
    required List<List<int>> dayIndexes,
    required int? selectedDay,
    required String? selectedRoom,
    required String roomLabel,
    required String planZone,
    required bool canChange,
    required Set<String> hiddenFields,
  }) {
    final nestRooms = activities.any(
      (activity) => storedRoomName(activity.roomName) != null,
    );
    if (daySpan.isEmpty) {
      return _eventRoomSections(
        dayNumber: 1,
        indexes: [for (var index = 0; index < activities.length; index++) index],
        activities: activities,
        shownTimes: shownTimes,
        planZone: planZone,
        roomLabel: roomLabel,
        selectedRoom: selectedRoom,
        canChange: canChange,
        hiddenFields: hiddenFields,
        nested: nestRooms,
      );
    }
    final widgets = <Widget>[];
    for (var dayIndex = 0; dayIndex < daySpan.length; dayIndex++) {
      final day = daySpan[dayIndex];
      if (selectedDay != null && day.number != selectedDay) continue;
      final indexes = dayIndexes[dayIndex];
      if (indexes.isEmpty) {
        if (selectedRoom != null) continue;
        widgets.add(
          _itineraryDaySection(
            day: day,
            indexes: indexes,
            activities: activities,
            shownTimes: shownTimes,
            planZone: planZone,
            canChange: canChange,
            hiddenFields: hiddenFields,
          ),
        );
        continue;
      }
      final sections = _eventRoomSections(
        dayNumber: day.number,
        indexes: indexes,
        activities: activities,
        shownTimes: shownTimes,
        planZone: planZone,
        roomLabel: roomLabel,
        selectedRoom: selectedRoom,
        canChange: canChange,
        hiddenFields: hiddenFields,
        nested: nestRooms,
      );
      if (sections.isEmpty) continue;
      if (nestRooms) widgets.add(_itineraryDayHeader(day.label));
      widgets.addAll(sections);
    }
    return widgets;
  }

  List<Widget> _eventRoomSections({
    required int dayNumber,
    required List<int> indexes,
    required List<Activity> activities,
    required List<_ShownActivityTimes> shownTimes,
    required String planZone,
    required String roomLabel,
    required String? selectedRoom,
    required bool canChange,
    required Set<String> hiddenFields,
    required bool nested,
  }) {
    final groups = eventRoomGroups(
      dayNumber: dayNumber,
      roomLabel: roomLabel,
      indexes: indexes,
      roomNames: [for (final activity in activities) activity.roomName],
    );
    return [
      for (final group in groups)
        if (selectedRoom == null || group.roomName == selectedRoom)
          _eventRoomSection(
            dayNumber: dayNumber,
            group: group,
            activities: activities,
            shownTimes: shownTimes,
            planZone: planZone,
            canChange: canChange,
            hiddenFields: hiddenFields,
            nested: nested,
          ),
    ];
  }

  Widget _eventRoomSection({
    required int dayNumber,
    required EventRoomGroup group,
    required List<Activity> activities,
    required List<_ShownActivityTimes> shownTimes,
    required String planZone,
    required bool canChange,
    required Set<String> hiddenFields,
    required bool nested,
  }) {
    final indexes = group.indexes;
    final activityPad = nested ? const EdgeInsets.only(left: 24) : EdgeInsets.zero;
    final blocks = <Widget>[
      nested
          ? ItineraryRoomHeader(label: group.title)
          : _itineraryDayHeader(group.header),
    ];
    if (!canChange) {
      for (final index in indexes) {
        blocks.add(
          Padding(
            padding: activityPad,
            child: _activityBlock(
              blockKey: ValueKey('guest-$dayNumber-$index'),
              activity: activities[index],
              times: shownTimes[index],
              dayHeader: null,
              planZone: planZone,
              canChange: false,
              hiddenFields: hiddenFields,
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: blocks,
      );
    }
    blocks.add(
      Padding(
        padding: activityPad,
        child: ReorderableListView.builder(
          key: ValueKey('day-$dayNumber-room-${group.roomName ?? ''}'),
          shrinkWrap: true,
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: indexes.length,
          onReorderItem: (oldIndex, newIndex) {
            _reorderWithinSlots(indexes, oldIndex, newIndex);
          },
          itemBuilder: (context, localIndex) {
            final index = indexes[localIndex];
            final activity = activities[index];
            final activityId = activity.id;
            return _activityBlock(
              blockKey: ValueKey(
                activityId == null || activityId.isEmpty
                    ? 'activity-$dayNumber-$index'
                    : activityId,
              ),
              activity: activity,
              times: shownTimes[index],
              dayHeader: null,
              planZone: planZone,
              canChange: true,
              hiddenFields: hiddenFields,
              dragIndex: localIndex,
            );
          },
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }

  Widget _editingHint(String? activityId) {
    if (activityId == null || activityId.isEmpty) return const SizedBox.shrink();
    final self =
        Provider.of<UserProvider>(context, listen: false).currentUserId ??
        _selfId;
    final names = <String>[
      for (final user in _viewers)
        if (user.userId != self && user.activityId == activityId) user.name,
    ];
    if (names.isEmpty) return const SizedBox.shrink();
    final label = names.length == 1
        ? '${names.first} is editing'
        : '${names.join(', ')} are editing';
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontStyle: FontStyle.italic,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _activityBlock({
    required Key blockKey,
    required Activity activity,
    required _ShownActivityTimes times,
    required String? dayHeader,
    required String planZone,
    required bool canChange,
    required Set<String> hiddenFields,
    int? dragIndex,
  }) {
    final activityId = activity.id;
    final endZone = _activityEndZone(activity, planZone);
    final shown = _shownPlan(
      Provider.of<PlanProvider>(context, listen: false),
    );
    final storedKey = _storedTypeKey(_activityStoredType(activity));
    final pathStops = flightPathStops(activity);
    final boatPath = boatingPathStops(activity);
    final showBoatMap = boatPath.length >= 2;
    final mapUri = storedKey == 'boating' ? null : activityMapIconUri(activity);
    final cardLines = _activityCardContent(
      activity,
      times,
      planZone,
      hiddenFields: hiddenFields,
      detailsRichText: shown.detailsRichText,
      timeFormat: shown.timeFormat,
    );
    final hasId = activityId != null && activityId.isNotEmpty;
    final readOnlyForm = activityFormIsReadOnly(
      canChange: canChange,
      linked: activity.linked,
    );
    final canEditCard = hasId && !readOnlyForm && dragIndex != null;
    final canOpenForm = hasId && (canEditCard || readOnlyForm);
    final canSelect = hasId &&
        activityCanSelectForDelete(canChange: canChange, linked: activity.linked);
    final selectingThis = canSelect && _selectedIds.contains(activityId);
    return Column(
      key: blockKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dayHeader != null)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 8),
            child: Text(
              dayHeader,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        GestureDetector(
          onLongPress: canSelect ? () => _beginSelect(activity) : null,
          child: Card(
          clipBehavior: canOpenForm || canSelect ? Clip.antiAlias : Clip.none,
          child: ItineraryCardBody(
            onEdit: _selecting && canSelect
                ? () => _toggleSelect(activity)
                : (canOpenForm
                    ? () => _openActivityEdit(activity, readOnly: readOnlyForm)
                    : null),
            child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final narrow = constraints.maxWidth < 600;
                    final storedType = _activityStoredType(activity);
                    final heading = ItineraryActivityHeading(
                      dragIndex: dragIndex != null && !activity.linked && !_selecting
                          ? dragIndex
                          : null,
                      icon: activityTypeIcon(storedType),
                      iconTooltip: activityTypeLabel(storedType),
                      name: activity.name.trim(),
                      narrow: narrow,
                    );
                    final showFlightPath = pathStops.length >= 2;
                    final actions = <Widget>[
                      if (_selecting && canSelect)
                        Checkbox(
                          key: ValueKey('activity-select|$activityId'),
                          value: selectingThis,
                          onChanged: _deletingSelection
                              ? null
                              : (_) => _toggleSelect(activity),
                        ),
                      if (showFlightPath || showBoatMap || mapUri != null)
                        IconButton(
                          tooltip: showFlightPath
                              ? 'Flight path'
                              : showBoatMap
                                  ? 'Map'
                                  : 'Directions',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.map),
                          onPressed: () {
                            if (showFlightPath) {
                              _openFlightPath(pathStops);
                            } else if (showBoatMap) {
                              _openFlightPath(
                                boatPath,
                                title: 'Map',
                                unavailableMessage: 'Could not load the map.',
                              );
                            } else if (storedKey == 'ferry' ||
                                storedKey == 'train' ||
                                storedKey == 'shuttle') {
                              _openBoatChart(mapUri!);
                            } else {
                              _openDirections(activity);
                            }
                          },
                        ),
                      if (activityId != null && activityId.isNotEmpty) ...[
                        IconButton(
                          tooltip: 'Attachments',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.attach_file),
                          onPressed: () => _openAttachments(activity),
                        ),
                        IconButton(
                          tooltip: 'History',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.history),
                          onPressed: () => _openActivityHistory(activity),
                        ),
                      ],
                      if (canEditCard) ...[
                        IconButton(
                          tooltip: 'Insert above',
                          visualDensity: VisualDensity.compact,
                          icon: const _PlusArrowIcon(up: true),
                          onPressed: () {
                            final storedIndex = _storedItineraryIndex(activity);
                            final atTop = storedIndex <= 0;
                            final rows = Provider.of<PlanProvider>(
                              context,
                              listen: false,
                            ).itineraryActivities;
                            final anchor = atTop
                                ? defaultChainStart(
                                    existingStarts: [
                                      for (final row in rows)
                                        row.startTime ?? row.endTime,
                                    ],
                                    planTimeZone: planZone,
                                  )
                                : _insertAnchorAbove(storedIndex, activity);
                            String? priorZone;
                            if (!atTop &&
                                storedIndex > 0 &&
                                storedIndex <= rows.length) {
                              priorZone = _activityEndZone(
                                rows[storedIndex - 1],
                                planZone,
                              );
                            }
                            _addActivity(
                              insertBefore: activityId,
                              insertIndex: storedIndex,
                              initialStart: anchor,
                              initialEnd: anchor,
                              aboveInstant: atTop ? null : anchor,
                              priorEndZone: priorZone,
                              useDefaultStart: false,
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'Insert below',
                          visualDensity: VisualDensity.compact,
                          icon: const _PlusArrowIcon(up: false),
                          onPressed: () {
                            final storedIndex = _storedItineraryIndex(activity);
                            final anchor =
                                activity.endTime ?? activity.startTime;
                            _addActivity(
                              insertAfter: activityId,
                              insertIndex: storedIndex < 0
                                  ? null
                                  : storedIndex + 1,
                              initialStart: anchor,
                              initialEnd: anchor,
                              aboveInstant: anchor,
                              priorEndZone: endZone,
                              useDefaultStart: false,
                            );
                          },
                        ),
                      ],
                    ];
                    if (narrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          heading,
                          if (actions.isNotEmpty) Row(children: actions),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: heading),
                        ...actions,
                      ],
                    );
                  },
                ),
                _editingHint(activityId),
                if (activity.weather != null)
                  ActivityWeatherLine(weather: activity.weather!),
                _itineraryWarnings(activity),
                if (activityId != null && activityId.isNotEmpty)
                  _activityReactionRow(activity),
                if (cardLines.above.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: cardLines.above,
                  ),
                const Padding(
                  padding: EdgeInsets.only(top: 8, bottom: 4),
                  child: Divider(),
                ),
                if (cardLines.below.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: cardLines.below,
                  ),
              ],
            ),
          ),
          ),
        ),
        ),
      ],
    );
  }

  Future<void> _finishReactionResult(
    ActivityReactionResult result,
    ScaffoldMessengerState messenger,
    UserProvider userProvider,
    PlanProvider planProvider,
    NavigatorState navigator,
  ) async {
    if (!mounted) return;
    if (result.status == 401) {
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (result.status != 200) {
      messenger.showSnackBar(
        SnackBar(content: Text(result.error ?? 'Could not save the vote')),
      );
    }
  }

  Future<void> _vote(Activity activity, String type) async {
    final activityId = activity.id;
    if (activityId == null || activityId.isEmpty) return;
    if (_reactionBusy.contains(activityId)) return;
    setState(() => _reactionBusy.add(activityId));
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final mine = planProvider.reactionsFor(activityId).mine(type);
    final result = mine
        ? await planProvider.clearActivityReaction(
            activityId: activityId,
            type: type,
            token: userProvider.token,
          )
        : await planProvider.setActivityReaction(
            activityId: activityId,
            type: type,
            token: userProvider.token,
          );
    if (!mounted) return;
    setState(() => _reactionBusy.remove(activityId));
    await _finishReactionResult(
      result,
      messenger,
      userProvider,
      planProvider,
      navigator,
    );
  }

  Widget _activityReactionRow(Activity activity) {
    final activityId = activity.id ?? '';
    final summary = Provider.of<PlanProvider>(context).reactionsFor(activityId);
    final busy = _reactionBusy.contains(activityId);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          _reactionButton(
            activity: activity,
            type: 'up',
            tooltip: 'Thumbs up',
            icon: summary.mine('up')
                ? Icons.thumb_up
                : Icons.thumb_up_outlined,
            count: summary.count('up'),
            mine: summary.mine('up'),
            busy: busy,
          ),
          _reactionButton(
            activity: activity,
            type: 'down',
            tooltip: 'Thumbs down',
            icon: summary.mine('down')
                ? Icons.thumb_down
                : Icons.thumb_down_outlined,
            count: summary.count('down'),
            mine: summary.mine('down'),
            busy: busy,
          ),
        ],
      ),
    );
  }

  Widget _reactionButton({
    required Activity activity,
    required String type,
    required String tooltip,
    required int count,
    required bool mine,
    required bool busy,
    IconData? icon,
    String? label,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: mine ? '$tooltip, your vote, $count' : '$tooltip, $count',
      child: TextButton(
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: Size.zero,
          backgroundColor: mine ? scheme.primaryContainer : null,
          foregroundColor: mine ? scheme.onPrimaryContainer : scheme.onSurface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: busy ? null : () => _vote(activity, type),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) Icon(icon, size: 16),
            if (icon != null) const SizedBox(width: 4),
            if (label != null) Text(label),
            if (label != null) const SizedBox(width: 4),
            Text('$count'),
          ],
        ),
      ),
    );
  }

  Widget _itineraryWarnings(Activity activity) {
    final warnings = Provider.of<PlanProvider>(context).warningsFor(activity.id);
    if (warnings.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final warning in warnings)
            _itineraryWarningButton(
              icon: Icons.warning_amber_outlined,
              label: warning.message,
              detail: warning.message,
            ),
        ],
      ),
    );
  }

  Widget _itineraryWarningButton({
    required IconData icon,
    required String label,
    required String detail,
  }) {
    final color = Theme.of(context).brightness == Brightness.dark
        ? Colors.deepOrange.shade200
        : Colors.deepOrange.shade800;
    return InkWell(
      onTap: () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(detail)),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: TextStyle(color: color, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openActivityHistory(Activity activity) async {
    final activityId = activity.id;
    if (activityId == null || activityId.isEmpty) return;
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final storedRole = planProvider.viewerStoredRole(
      widget.plan.id,
      userProvider.currentUserId,
    );
    final restored = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ActivityHistoryScreen(
          activityId: activityId,
          canRestore: canAddActivity(storedRole) &&
              !(Provider.of<UserProvider>(context, listen: false)
                      .planAccess
                      ?.readOnly ??
                  false) &&
              !_trialReadOnly(planProvider),
          timeFormat: _shownPlan(planProvider).timeFormat,
          timeZone: _shownPlan(planProvider).timeZone,
        ),
      ),
    );
    if (restored == true && mounted) await _load();
  }

  Future<void> _openFlightPath(
    List<FlightStop> stops, {
    String title = 'Flight path',
    String unavailableMessage = '',
  }) async {
    if (stops.length < 2) return;
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final plans = Provider.of<PlanProvider>(context, listen: false);
    final planId = widget.plan.id;
    final caption = flightPathCaption(stops);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(caption.isEmpty ? title : caption),
        content: SizedBox(
          width: 420,
          child: FlightPathMap(
            planId: planId,
            stops: stops,
            token: token,
            unavailableMessage: unavailableMessage,
            load: (next) => plans.fetchPlanFlightMap(
              planId: planId,
              stops: [for (final stop in next) stop.token],
              token: token,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openBoatChart(Uri uri) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not open directions')),
        );
      }
    } catch (error) {
      logger.e('Could not open boat chart: $error');
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open directions')),
      );
    }
  }

  Future<void> _openDirections(Activity activity) async {
    final walking =
        _storedTypeKey(_activityStoredType(activity)) == 'walking_or_cycling';
    if (walking) {
      if (_walkingDirectionsUri(activity) == null) return;
    } else if (_activityDirectionsUri(activity) == null) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final storedPre = await AppConfig.storedDirectionsBufferHours(
      userProvider.currentUserId,
    );
    if (!mounted) return;
    final shown = _shownPlan(planProvider);
    final userPre = storedPre ??
        userProvider.currentUser?.directionsPreVisitHours ??
        defaultDirectionsPreVisitHours;
    final userPost = userProvider.currentUser?.directionsPostVisitHours ??
        defaultDirectionsPostVisitHours;
    final bufferHours = effectiveDirectionsHours(
      planHours: shown.directionsPreVisitHours,
      userHours: userPre,
    );
    final postVisitHours = effectiveDirectionsHours(
      planHours: shown.directionsPostVisitHours,
      userHours: userPost,
    );
    final sorted = activitiesByUtcStart(planProvider.itineraryActivities);
    final prior = walking
        ? priorWalkingDirectionsStop(sorted, activity)
        : _priorDirectionsStop(sorted, activity);
    final fromCurrent = _directionsFromCurrentLocation(
      activity: activity,
      prior: prior,
      bufferHours: bufferHours,
      postVisitHours: postVisitHours,
      now: DateTime.now(),
    );
    final uri = walking
        ? _walkingDirectionsUri(
            activity,
            originStop: fromCurrent ? null : prior,
          )
        : (fromCurrent
            ? _activityDirectionsUri(activity)
            : _activityDirectionsUri(activity, originStop: prior));
    if (uri == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          fromCurrent ? 'From current location' : 'From prior activity location',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not open directions')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open directions')),
      );
    }
  }

  Future<void> _openPlanEdit(Plan plan, String? storedRole) async {
    final viewer = Provider.of<UserProvider>(context, listen: false);
    final removed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => _PlanEditScreen(
          plan: plan,
          canDelete: canShowPlanDelete(
            plan: plan,
            storedRole: storedRole,
            userId: viewer.currentUserId,
            readOnly: viewer.planAccess?.readOnly ?? false,
          ),
        ),
      ),
    );
    if (removed == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _openAiEdit() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _AiEditSheet(planId: widget.plan.id),
    );
    if (!mounted || result == null) return;
    if (result == 'unauthorized') {
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (result == true) await _load();
  }

  Future<void> _openPlanDay() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    final shown = _shownPlan(planProvider);
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _PlanDaySheet(
        planId: widget.plan.id,
        planTimeZone: shown.timeZone,
        timeFormat: shown.timeFormat,
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'unauthorized') {
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (result == true) await _load();
  }

  Future<void> _openAirlineNotice() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    final result = await showDialog<Object>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _AirlineNoticeSheet(
        planId: widget.plan.id,
        timeFormat: _shownPlan(planProvider).timeFormat,
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'unauthorized') {
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (result == true) await _load();
  }

  Future<void> _openOptimizeDay(int day) async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    final shown = _shownPlan(planProvider);
    final activities = activitiesByUtcStart(planProvider.itineraryActivities);
    final shownTimes = _shownActivityTimes(activities);
    final daySpan = _daySpan(activities, shownTimes, shown.timeZone);
    if (daySpan.isEmpty) return;
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _OptimizeDaySheet(
        planId: widget.plan.id,
        days: daySpan,
        initialDay: day,
        planTimeZone: shown.timeZone,
        timeFormat: shown.timeFormat,
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'unauthorized') {
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (result == true) await _load();
  }

  bool _showLinkMyPlan(Plan plan) {
    if (plan.sourcePlanId.trim().isNotEmpty) return false;
    if (plan.id == widget.plan.id &&
        widget.plan.sourcePlanId.trim().isNotEmpty) {
      return false;
    }
    return true;
  }

  List<Activity> _linkChoices(List<Activity> activities) {
    return [
      for (final activity in activities)
        if (!activity.linked && (activity.id ?? '').isNotEmpty) activity,
    ];
  }

  Future<void> _linkMyPlan(Plan plan) async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final sourceId = plan.sourcePlanId.trim();
    final updating = sourceId.isNotEmpty;
    final List<Activity> choices;
    if (updating) {
      final read = await planProvider.readItinerary(
        planId: sourceId,
        token: userProvider.token,
      );
      if (!mounted) return;
      if (read.status == 401) {
        await _endSession(userProvider, planProvider, navigator);
        return;
      }
      if (read.status != 200) {
        messenger.showSnackBar(
          SnackBar(content: Text(read.error ?? 'Could not load activities')),
        );
        return;
      }
      choices = _linkChoices(read.activities);
    } else {
      choices = _linkChoices(planProvider.itineraryActivities);
    }
    final selected = await showDialog<List<String>>(
      context: context,
      builder: (context) => _LinkActivitiesDialog(
        activities: choices,
        checkedIds: updating ? plan.linkedActivityIds.toSet() : const {},
        actionLabel: updating ? 'Save' : 'Link',
      ),
    );
    if (selected == null || !mounted) return;
    if (updating) {
      final result = await planProvider.updateLinkedActivities(
        planId: plan.id,
        activityIds: selected,
        token: userProvider.token,
      );
      if (!mounted) return;
      if (result.status == 401) {
        await _endSession(userProvider, planProvider, navigator);
        return;
      }
      if (result.status != 200) {
        messenger.showSnackBar(
          SnackBar(content: Text(result.error ?? 'Could not update the links')),
        );
        return;
      }
      final saved = result.plan;
      if (saved != null) _plan = saved;
      await _load();
      return;
    }
    final result = await planProvider.linkPersonalPlan(
      planId: plan.id,
      activityIds: selected,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (result.status == 401) {
      await _endSession(userProvider, planProvider, navigator);
      return;
    }
    if (result.status == 403) {
      messenger.showSnackBar(
        SnackBar(content: Text(result.error ?? 'Not allowed')),
      );
      return;
    }
    final created = result.plan;
    if (result.status != 201 || created == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(result.error ?? 'Could not link a plan')),
      );
      return;
    }
    await navigator.push(
      MaterialPageRoute(
        builder: (context) => PlanDetailScreen(plan: created),
      ),
    );
  }

  Future<void> _openPeople(Plan plan) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PlanPeopleScreen(plan: plan),
      ),
    );
  }

  void _openChat(Plan plan) {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    _startPresence(userProvider.token);
    final connection = _presence;
    if (connection == null) return;
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final role = planProvider.viewerStoredRole(
      plan.id,
      userProvider.currentUserId,
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ChatScreen(
          planId: plan.id,
          canSend: guestChatAllowsSend(role, plan.guestChatMode),
          guest: storedRoleIsGuest(role),
          unavailable: guestChatUnavailable(role, plan.guestChatMode),
          connection: connection,
          currentUserId: userProvider.currentUserId ?? _selfId,
          timeFormat: plan.timeFormat,
          timeZone: plan.timeZone,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final planProvider = Provider.of<PlanProvider>(context);
    final shownPlan = _shownPlan(planProvider);
    final viewerId = context.watch<UserProvider>().currentUserId;
    final appBarRole = planProvider.viewerStoredRole(shownPlan.id, viewerId);
    final hideChat = guestChatUnavailable(appBarRole, shownPlan.guestChatMode);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          shownPlan.name,
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
        actions: [
          TextButton(
            onPressed: () => _printPlan(shownPlan),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            child: const Text('Print'),
          ),
          if (canAddActivity(appBarRole))
            TextButton(
              onPressed: _resortByStartTime,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              child: const Text('Re-Sort'),
            ),
          if (canShowPlanEdit(
            plan: shownPlan,
            storedRole: appBarRole,
            userId: viewerId,
          ))
            TextButton(
              onPressed: () => _openPlanEdit(shownPlan, appBarRole),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              child: const Text('Edit'),
            ),
          if (!hideChat)
            TextButton(
              onPressed: () => _openChat(shownPlan),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              child: const Text('Chat'),
            ),
          TextButton(
            onPressed: () => _openPeople(shownPlan),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            child: const Text('People'),
          ),
          const LogoutAction(),
        ],
      ),
      body: Consumer<PlanProvider>(
        builder: (context, planProvider, child) {
          if (!_loaded || planProvider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_status == 403) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  planProvider.itineraryError ??
                      'Not allowed to view this itinerary',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20),
                ),
              ),
            );
          }
          if (_status != 200) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  planProvider.itineraryError ?? 'Could not load activities',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final viewer = context.watch<UserProvider>();
          final storedRole = planProvider.viewerStoredRole(
            widget.plan.id,
            viewer.currentUserId,
          );
          final shown = _shownPlan(planProvider);
          final roleText = storedRole == null
              ? null
              : planRoleLabel(shown.type, storedRole);
          final activities = activitiesByUtcStart(
            planProvider.itineraryActivities,
          );
          final readOnly = viewer.planAccess?.readOnly ?? false;
          final trialReadOnly = shown.trialReadOnly;
          final canChange = canAddActivity(storedRole);
          final trialLabel = viewer.planAccess?.trialEndsLabel;
          final shownTimes = _shownActivityTimes(activities);
          final daySpan = _daySpan(activities, shownTimes, shown.timeZone);
          final dayIndexes = _dayIndexes(
            activities,
            shownTimes,
            daySpan,
            shown.timeZone,
          );
          final selectedDay = daySpan.any((day) => day.number == _itineraryDay)
              ? _itineraryDay
              : null;
          final eventPlan = isEventPlan(shown.type);
          final roomLabel = displayRoomLabel(shown.roomLabel);
          final roomChoices = eventPlan
              ? eventRoomChoices([
                  for (final activity in activities) activity.roomName,
                ])
              : const <String>[];
          final selectedRoom =
              roomChoices.contains(_roomFilter) ? _roomFilter : null;
          final showDayFilter = daySpan.isNotEmpty;
          final showRoomFilter = eventPlan && activities.isNotEmpty;
          final showFilters = showDayFilter || showRoomFilter;
          final hiddenFields = _guestHiddenFields(shown, storedRole);
          final dateLine = planHeaderDateLine(
            activities,
            planTimeZone: shown.timeZone,
          );
          final selfId = viewer.currentUserId ?? _selfId;
          final others = [
            for (final user in _viewers)
              if (selfId == null || user.userId != selfId) user,
          ];

          final showAiEdit = canChange && !trialReadOnly;
          final showAdd = canChange && !readOnly && !trialReadOnly;
          final showSelect = activitySelectVisible(
            storedRole: storedRole,
            trialReadOnly: trialReadOnly,
            readOnly: readOnly,
          );
          final showOptimize =
              showAdd && daySpan.isNotEmpty;
          final barExtent = 48.0 +
              (showAiEdit || showAdd || showOptimize || showSelect ? 48.0 : 0) +
              (_selecting ? 48.0 : 0) +
              (showFilters ? 56.0 : 0);
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
              if (_offlineName != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Offline — showing saved copy',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PlanTitleImageHeader(
                        planId: shown.id,
                        planName: shown.name,
                        token: viewer.token,
                        canEdit: false,
                      ),
                      if (others.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Also viewing: ${others.map((user) => user.name).join(', ')}',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      if (trialLabel != null) ...[
                        Text(trialLabel),
                        const SizedBox(height: 8),
                      ],
                      if (_linkedSource != null) ...[
                        Text('Linked to: ${_linkedSource!.name}'),
                        for (final member in _linkedPlanners)
                          Text(
                            '${planRoleLabel(_linkedSource!.type, member.role)}: ${member.email.trim()}',
                          ),
                      ],
                      if (!hiddenFields.contains('destination'))
                        Text(
                          '${planPlaceLabel(shown.type)}: ${storedPlanPlace(shown.type, shown.destination, shown.location)}',
                        ),
                      if (roleText != null) Text('Role: $roleText'),
                      if (!hiddenFields.contains('budget'))
                        Text('Budget: ${formatPlanBudget(shown.budget)}'),
                      if (!hiddenFields.contains('cost'))
                        Text(
                          'Activity costs: ${formatPlanMoney(_planActualCost(activities))}',
                        ),
                      if (dateLine != null) Text(dateLine),
                      if (canEditPlan(storedRole))
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) =>
                                      FindStartDatesScreen(plan: shown),
                                ),
                              );
                            },
                            child: const Text(findGoodStartDatesLabel),
                          ),
                        ),
                      Text('State: ${shown.planningState}'),
                      if (shown.basedOnTitle.trim().isNotEmpty)
                        Text(
                          shown.basedOnCreator.trim().isEmpty
                              ? 'Based on ${shown.basedOnTitle.trim()}'
                              : 'Based on ${shown.basedOnTitle.trim()} by ${shown.basedOnCreator.trim()}',
                        ),
                      if (_showLinkMyPlan(shown))
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => _linkMyPlan(shown),
                            child: const Text('Link To This Plan'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: PlanAttachmentsSection(planId: shown.id),
                ),
              ),
              ItineraryAdBanner(showAds: planProvider.showAds),
                    ],
                  ),
                ),
              ),
              SliverPersistentHeader(
                pinned: true,
                delegate: _PinnedItineraryBar(
                  extent: barExtent,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Itinerary',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        _itineraryActions(
                          showAiEdit: showAiEdit,
                          showAdd: showAdd,
                          showOptimize: showOptimize,
                          showSelect: showSelect,
                          optimizeDay: selectedDay ??
                              (daySpan.isEmpty ? null : daySpan.first.number),
                          storedRole: storedRole,
                          trialReadOnly: trialReadOnly,
                        ),
                        if (_selecting && showSelect)
                          SizedBox(
                            height: 48,
                            child: Row(
                              children: [
                                Text(
                                  '${_selectedIds.length} selected',
                                  key: const ValueKey('activity-selection-count'),
                                ),
                                const Spacer(),
                                TextButton(
                                  key: const ValueKey('activity-selection-delete'),
                                  onPressed: _selectedIds.isEmpty || _deletingSelection
                                      ? null
                                      : _deleteSelection,
                                  child: const Text('Delete'),
                                ),
                                TextButton(
                                  key: const ValueKey('activity-selection-cancel'),
                                  onPressed: _deletingSelection
                                      ? null
                                      : () => setState(_clearSelection),
                                  child: const Text('Cancel'),
                                ),
                              ],
                            ),
                          ),
                        if (showFilters)
                          Row(
                            children: [
                              if (showDayFilter)
                                Expanded(
                                  child: _dayFilter(
                                    selectedDay: selectedDay,
                                    daySpan: daySpan,
                                  ),
                                ),
                              if (showDayFilter && showRoomFilter)
                                const SizedBox(width: 12),
                              if (showRoomFilter)
                                Expanded(
                                  child: _roomFilterMenu(
                                    selectedRoom: selectedRoom,
                                    roomNames: roomChoices,
                                    roomLabel: roomLabel,
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
              if (activities.isEmpty)
                const Center(
                  child: Text(
                    'No activities yet',
                    style: TextStyle(fontSize: 20),
                    textAlign: TextAlign.center,
                  ),
                )
              else if (eventPlan)
                ..._eventItinerary(
                  activities: activities,
                  shownTimes: shownTimes,
                  daySpan: daySpan,
                  dayIndexes: dayIndexes,
                  selectedDay: selectedDay,
                  selectedRoom: selectedRoom,
                  roomLabel: roomLabel,
                  planZone: shown.timeZone,
                  canChange: canChange,
                  hiddenFields: hiddenFields,
                )
              else if (daySpan.isEmpty)
                _itineraryActivityList(
                  activities: activities,
                  shownTimes: shownTimes,
                  dayHeaders: _dayHeaders(
                    activities,
                    shownTimes,
                    shown.timeZone,
                  ),
                  planZone: shown.timeZone,
                  canChange: canChange,
                  hiddenFields: hiddenFields,
                )
              else
                for (var dayIndex = 0; dayIndex < daySpan.length; dayIndex++)
                  if (selectedDay == null ||
                      daySpan[dayIndex].number == selectedDay)
                    _itineraryDaySection(
                      day: daySpan[dayIndex],
                      indexes: dayIndexes[dayIndex],
                      activities: activities,
                      shownTimes: shownTimes,
                      planZone: shown.timeZone,
                      canChange: canChange,
                      hiddenFields: hiddenFields,
                    ),
              ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String _pdfCostCell(Activity activity) {
  final cost = activity.cost;
  if (cost == null) return '';
  final money = formatPlanMoney(cost);
  // A missing cost is stored as 0, which formats as $0.00.
  if (money == formatPlanMoney(0)) return '';
  final mark = activity.costType == CostType.actual ? 'act' : 'est';
  return 'Cost($mark):\n$money';
}

Set<String> _guestHiddenFields(Plan plan, String? storedRole) {
  if (storedRole?.trim() != 'Guest') return const {};
  return plan.hiddenFields.toSet();
}

List<PlanPdfRow> _eventPdfRows({
  required List<Activity> activities,
  required String planZone,
  required String roomLabel,
  required Set<String> hiddenFields,
  required Map<String, Uint8List> mapsByPlace,
  Map<String, Uint8List> flightMaps = const {},
  bool detailsRichText = false,
  String timeFormat = '24',
}) {
  final shownTimes = _shownActivityTimes(activities);
  final nestRooms = activities.any(
    (activity) => storedRoomName(activity.roomName) != null,
  );
  final rows = <PlanPdfRow>[];
  void addIndexes(int dayNumber, List<int> indexes, String? dayLabel) {
    final groups = eventRoomGroups(
      dayNumber: dayNumber,
      roomLabel: roomLabel,
      indexes: indexes,
      roomNames: [for (final activity in activities) activity.roomName],
    );
    var openedDay = false;
    for (final group in groups) {
      for (var local = 0; local < group.indexes.length; local++) {
        final index = group.indexes[local];
        rows.add(
          _pdfActivityRow(
            activities[index],
            shownTimes[index],
            nestRooms
                ? (openedDay ? null : dayLabel)
                : (local == 0 ? group.header : null),
            planZone,
            roomHeader: nestRooms && local == 0 ? group.title : null,
            hiddenFields: hiddenFields,
            map: _pdfMapArt(activities[index], mapsByPlace, flightMaps),
            detailsRichText: detailsRichText,
            timeFormat: timeFormat,
          ),
        );
        openedDay = true;
      }
    }
  }

  final daySpan = _daySpan(activities, shownTimes, planZone);
  if (daySpan.isEmpty) {
    addIndexes(
      1,
      [for (var index = 0; index < activities.length; index++) index],
      null,
    );
    return rows;
  }
  final dayIndexes = _dayIndexes(activities, shownTimes, daySpan, planZone);
  for (var dayIndex = 0; dayIndex < daySpan.length; dayIndex++) {
    final day = daySpan[dayIndex];
    addIndexes(day.number, dayIndexes[dayIndex], nestRooms ? day.label : null);
  }
  return rows;
}

class _PdfMapArt {
  final Uint8List? image;
  final String key;
  final String caption;

  const _PdfMapArt({this.image, this.key = '', this.caption = ''});
}

_PdfMapArt _pdfMapArt(
  Activity activity,
  Map<String, Uint8List> mapsByPlace,
  Map<String, Uint8List> flightMaps,
) {
  final id = activity.id?.trim() ?? '';
  final flight = id.isEmpty ? null : flightMaps[id];
  if (flight != null && flight.isNotEmpty) {
    final flightStops = flightPathStops(activity);
    final routeStops = flightStops.length >= 2
        ? flightStops
        : placePairPathStops(activity);
    return _PdfMapArt(
      image: flight,
      key: flightStops.length >= 2 ? 'flight:$id' : 'route:$id',
      caption: flightPathCaption(routeStops),
    );
  }
  return _PdfMapArt(image: mapsByPlace[activity.googlePlaceId.trim()]);
}

PlanPdfRow _pdfActivityRow(
  Activity activity,
  _ShownActivityTimes times,
  String? dayHeader,
  String planZone, {
  String? roomHeader,
  Set<String> hiddenFields = const {},
  _PdfMapArt map = const _PdfMapArt(),
  bool detailsRichText = false,
  String timeFormat = '24',
}) {
  final storedType = activity.typeLabel.trim().isEmpty
      ? activity.type.name
      : activity.typeLabel.trim();
  return PlanPdfRow(
    dayHeader: dayHeader,
    roomHeader: roomHeader,
    type: activityTypeLabel(storedType),
    name: activity.name.trim(),
    start: _pdfClock(
      times.start,
      _activityStartZone(activity, planZone),
      timeFormat: timeFormat,
      planTimeZone: planZone,
    ),
    end: _pdfClock(
      times.end,
      _activityEndZone(activity, planZone),
      timeFormat: timeFormat,
      planTimeZone: planZone,
    ),
    duration: _durationLabel(activity),
    location: activity.location?.trim() ?? '',
    details: hiddenFields.contains('details')
        ? ''
        : _detailsLabel(activity, richText: detailsRichText),
    bookingReference: hiddenFields.contains('bookingReference')
        ? ''
        : activity.bookingReference?.trim() ?? '',
    origin: activity.origin?.trim() ?? '',
    originCountry: activity.originCountry?.trim() ?? '',
    destination: activity.destination?.trim() ?? '',
    cost: hiddenFields.contains('cost') ? '' : _pdfCostCell(activity),
    gate: activity.gate?.trim() ?? '',
    baggageClaim: activity.baggageClaim?.trim() ?? '',
    roomNumber: activity.roomNumber?.trim() ?? '',
    serviceProvider: activity.serviceProvider?.trim() ?? '',
    googlePlaceId: activity.googlePlaceId,
    mapImage: map.image,
    mapKey: map.key,
    mapCaption: map.caption,
    links: _pdfLinks(activity),
    weather: activity.weather?.pdfLine ?? '',
  );
}

List<PlanPdfLink> _pdfLinks(Activity activity) {
  if (!_typeUsesLinks(_activityStoredType(activity))) return const [];
  final links = <PlanPdfLink>[];
  for (final link in activity.urlLinks) {
    final url = link.linkUrl.trim();
    if (url.isEmpty) continue;
    final label = activityLinkLabel(
      linkTitle: link.linkTitle,
      linkName: link.linkName,
      linkUrl: url,
    );
    if (label.isEmpty) continue;
    links.add(PlanPdfLink(label: label, url: url));
  }
  return links;
}

String formatPlanBudget(num? amount) {
  if (amount == null) return 'not set';
  return formatPlanMoney(amount);
}

String formatPlanMoney(num amount) {
  return NumberFormat.currency(
    locale: 'en_US',
    symbol: r'$',
    decimalDigits: 2,
  ).format(amount);
}

double _planActualCost(List<Activity> activities) {
  var total = 0.0;
  for (final activity in activities) {
    final cost = activity.cost;
    if (cost != null) total += cost;
  }
  return total;
}

String _costBoxText(double? cost) {
  if (cost == null) return '';
  if (cost == cost.roundToDouble()) return cost.round().toString();
  return cost.toString();
}

String _storedCostType(Activity? activity) {
  if (activity?.costType == CostType.actual) return 'actual';
  return 'estimated';
}

class _ActivityFields {
  final String name;
  final String type;
  final DateTime? start;
  final DateTime? end;
  final String timeZone;
  final String startTimeZone;
  final String endTimeZone;
  final String location;
  final String googlePlaceId;
  final String details;
  final String bookingReference;
  final double? cost;
  final String costType;
  final String? gate;
  final String? baggageClaim;
  final String? roomNumber;
  final bool ignoreOverlaps;
  final String? origin;
  final String originGooglePlaceId;
  final String? originCountry;
  final String? destination;
  final String destinationGooglePlaceId;
  final String? originTimeZone;
  final String? destinationTimeZone;
  final int? durationMinutes;
  final bool writeStart;
  final bool writeEnd;
  final bool writeDuration;
  final List<FlightLeg>? legs;
  final String? roomName;
  final String serviceProvider;
  final List<UrlLink> urlLinks;

  const _ActivityFields({
    required this.name,
    required this.type,
    required this.start,
    required this.end,
    required this.timeZone,
    required this.startTimeZone,
    required this.endTimeZone,
    required this.location,
    required this.googlePlaceId,
    required this.details,
    required this.bookingReference,
    required this.cost,
    required this.costType,
    this.gate,
    this.baggageClaim,
    this.roomNumber,
    this.ignoreOverlaps = false,
    this.origin,
    this.originGooglePlaceId = '',
    this.originCountry,
    this.destination,
    this.destinationGooglePlaceId = '',
    this.originTimeZone,
    this.destinationTimeZone,
    this.durationMinutes,
    this.writeStart = false,
    this.writeEnd = false,
    this.writeDuration = false,
    this.legs,
    this.roomName,
    this.serviceProvider = '',
    this.urlLinks = const [],
  });
}

class _LegDurationEditor extends StatefulWidget {
  final TextEditingController minutes;
  final Key hoursKey;
  final Key minutesKey;

  const _LegDurationEditor({
    required this.minutes,
    required this.hoursKey,
    required this.minutesKey,
  });

  @override
  State<_LegDurationEditor> createState() => _LegDurationEditorState();
}

class _LegDurationEditorState extends State<_LegDurationEditor> {
  @override
  void initState() {
    super.initState();
    widget.minutes.addListener(_onMinutes);
  }

  @override
  void didUpdateWidget(covariant _LegDurationEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.minutes == widget.minutes) return;
    oldWidget.minutes.removeListener(_onMinutes);
    widget.minutes.addListener(_onMinutes);
  }

  @override
  void dispose() {
    widget.minutes.removeListener(_onMinutes);
    super.dispose();
  }

  void _onMinutes() {
    if (mounted) setState(() {});
  }

  /// Hours and minutes shown for a stored minute total. Invalid text stays blank.
  ({String hours, String minutes}) _parts(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return (hours: '', minutes: '');
    final total = int.tryParse(trimmed);
    if (total == null || total < 0) return (hours: '', minutes: '');
    return (hours: '${total ~/ 60}', minutes: '${total % 60}');
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).disabledColor;
    // Same size as Flight number and Airline. Gray text has no field border.
    final style = TextStyle(fontSize: 13, color: color);
    final parts = _parts(widget.minutes.text);
    final total = int.tryParse(widget.minutes.text.trim());
    final long = total != null && total > 24 * 60;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Duration',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
        ),
        const SizedBox(width: 6),
        if (long)
          Text(
            formatActivityDuration(total),
            key: widget.hoursKey,
            style: style,
          )
        else ...[
          Text(parts.hours, key: widget.hoursKey, style: style),
          const SizedBox(width: 2),
          Text('h', style: style),
          const SizedBox(width: 4),
          Text(parts.minutes, key: widget.minutesKey, style: style),
          const SizedBox(width: 2),
          Text('min', style: style),
        ],
      ],
    );
  }
}

class _ExtraLeg {
  final TextEditingController origin;
  final TextEditingController originCode;
  final TextEditingController destination;
  final TextEditingController destinationCode;
  final TextEditingController flightNumber;
  final TextEditingController airline;
  final TextEditingController duration;
  final TextEditingController departGate;
  final TextEditingController departBaggage;
  final TextEditingController arriveGate;
  final TextEditingController arriveBaggage;
  DateTime? departure;
  DateTime? arrival;
  String originZone;
  String destinationZone;
  bool originFollowsPrevious;
  bool airlineOverridden = false;

  _ExtraLeg({
    String origin = '',
    String originCode = '',
    String destination = '',
    String destinationCode = '',
    String flightNumber = '',
    String duration = '',
    this.departure,
    this.arrival,
    this.originZone = 'UTC',
    this.destinationZone = 'UTC',
    this.originFollowsPrevious = false,
  }) : origin = TextEditingController(text: origin),
       originCode = TextEditingController(text: originCode),
       destination = TextEditingController(text: destination),
       destinationCode = TextEditingController(text: destinationCode),
       flightNumber = TextEditingController(text: flightNumber),
       airline = TextEditingController(),
       duration = TextEditingController(text: duration),
       departGate = TextEditingController(),
       departBaggage = TextEditingController(),
       arriveGate = TextEditingController(),
       arriveBaggage = TextEditingController();

  void dispose() {
    origin.dispose();
    originCode.dispose();
    destination.dispose();
    destinationCode.dispose();
    flightNumber.dispose();
    airline.dispose();
    duration.dispose();
    departGate.dispose();
    departBaggage.dispose();
    arriveGate.dispose();
    arriveBaggage.dispose();
  }
}

String _storedActivityType(Activity? activity) {
  if (activity == null) return activityTypes.first;
  final stored = _readActivityType(activity.typeLabel.trim().isEmpty
      ? activity.type.name
      : activity.typeLabel.trim());
  for (final type in activityTypes) {
    if (type.toLowerCase() == stored.toLowerCase()) return type;
  }
  return stored;
}

List<String> activityTypeChoices(String selected) {
  final sorted = [...activityTypes]..sort(
    (left, right) => activityTypeLabel(left).compareTo(activityTypeLabel(right)),
  );
  if (sorted.contains(selected)) return sorted;
  return [selected, ...sorted];
}

/// Clock for the activity-type dialog. Tests replace it to check the one-second gap.
@visibleForTesting
DateTime Function() activityTypeDialogClock = DateTime.now;

/// Characters typed within one second extend [previous]. A longer gap starts over.
/// A gap of exactly one second still appends.
String activityTypeAheadPrefix({
  required String previous,
  required DateTime? lastTyped,
  required DateTime now,
  required String character,
}) {
  if (lastTyped == null ||
      now.difference(lastTyped) > const Duration(seconds: 1)) {
    return character;
  }
  return '$previous$character';
}

const _suggestPlaceTypes = <String, String>{
  'dining': 'Dining',
  'lodging': 'Hotel/Lodging',
  'attraction': 'Attraction',
  'tour': 'Tour',
};

const _aiEditExamples = <String>[
  'Add a free afternoon on day 2',
  'Make the dinner later',
  "What's missing on day 3?",
  'Move the museum to the morning',
];

Widget _sheetHeading(BuildContext context, String title) {
  return Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}

class _AiEditSheet extends StatefulWidget {
  final String planId;

  const _AiEditSheet({required this.planId});

  @override
  State<_AiEditSheet> createState() => _AiEditSheetState();
}

class _AiEditSheetState extends State<_AiEditSheet> {
  final _instructionController = TextEditingController();
  final List<AiCommandTurn> _history = [];
  var _loading = false;
  String? _error;
  String? _summary;
  Map<String, dynamic>? _proposal;

  @override
  void dispose() {
    _instructionController.dispose();
    super.dispose();
  }

  bool get _canApply {
    final action = _proposal?['action'];
    return action == 'add' || action == 'update' || action == 'delete';
  }

  Future<void> _propose() async {
    if (_loading) return;
    final instruction = _instructionController.text.trim();
    if (instruction.isEmpty) {
      setState(() => _error = 'Enter an instruction');
      return;
    }
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await planProvider.proposeAiCommand(
      planId: widget.planId,
      instruction: instruction,
      token: userProvider.token,
      history: [for (final turn in _history) turn.toJson()],
    );
    if (!mounted) return;
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to use AI.',
        token: userProvider.token,
      );
      setState(() => _loading = false);
      return;
    }
    if (result.status != 200 || result.proposal.isEmpty) {
      setState(() {
        _loading = false;
        _error = result.error ?? 'Could not propose an edit';
      });
      return;
    }
    final nextHistory = appendAiCommandHistory(
      _history,
      instruction,
      result.summary,
    );
    setState(() {
      _loading = false;
      _summary = result.summary;
      _proposal = result.proposal;
      _error = null;
      _history
        ..clear()
        ..addAll(nextHistory);
    });
    _instructionController.clear();
  }

  Future<void> _apply() async {
    final proposal = _proposal;
    if (_loading || proposal == null) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await planProvider.applyAiCommand(
      planId: widget.planId,
      proposal: proposal,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      setState(() => _loading = false);
      return;
    }
    if (result.status != 200 && result.status != 201) {
      setState(() {
        _loading = false;
        _error = result.error ?? 'Could not apply the edit';
      });
      return;
    }
    Navigator.pop(context, true);
  }

  String _proposalText(Map<String, dynamic> proposal) {
    final lines = <String>[];
    final action = (proposal['action'] ?? '').toString();
    if (action.isNotEmpty) lines.add('Action: $action');
    final activity = proposal['activity'];
    if (activity is Map) {
      _addLine(lines, 'Title', activity['title']);
      _addLine(lines, 'Type', activity['type']);
      _addLine(lines, 'Location', activity['location']);
      _addLine(lines, 'Start', activity['startTime']);
      _addLine(lines, 'End', activity['endTime']);
      _addLine(lines, 'Details', activity['details']);
      _addPlaceLine(lines, activity);
    }
    final changes = proposal['changes'];
    if (changes is Map) {
      _addLine(lines, 'Title', changes['title']);
      _addLine(lines, 'Start', changes['startTime']);
      _addLine(lines, 'End', changes['endTime']);
      _addLine(lines, 'Location', changes['location']);
      _addLine(lines, 'Details', changes['details']);
    }
    _addLine(lines, 'Activity', proposal['activityId']);
    final message = proposal['message'];
    if (message is String && message.trim().isNotEmpty) {
      lines.add(message.trim());
    }
    return lines.join('\n');
  }

  void _addPlaceLine(List<String> lines, Map activity) {
    final placeId = activity['googlePlaceId']?.toString().trim() ?? '';
    if (placeId.isEmpty) return;
    final name = activity['placeName']?.toString().trim() ?? '';
    lines.add(name.isEmpty ? 'Place: $placeId' : 'Place: $name');
  }

  String _confirmationText() {
    final summary = (_summary ?? '').trim();
    final activity = _proposal == null ? null : _proposal!['activity'];
    if (activity is! Map) return summary;
    final placeId = activity['googlePlaceId']?.toString().trim() ?? '';
    final name = activity['placeName']?.toString().trim() ?? '';
    if (placeId.isEmpty || name.isEmpty || summary.contains(name)) return summary;
    if (summary.isEmpty) return name;
    return '$summary\n$name';
  }

  void _fillExample(String example) {
    _instructionController.value = TextEditingValue(
      text: example,
      selection: TextSelection.collapsed(offset: example.length),
    );
    if (_error != null) setState(() => _error = null);
  }

  void _addLine(List<String> lines, String label, Object? value) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) return;
    lines.add('$label: $text');
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final proposal = _proposal;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetHeading(context, 'AI Edit'),
            const SizedBox(height: 12),
            if (_history.isNotEmpty) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 140),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final turn in _history)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '${turn.role == 'assistant' ? 'AI' : 'You'}: ${turn.content}',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (proposal != null) ...[
              if (_confirmationText().isNotEmpty)
                Text(
                  _confirmationText(),
                  style: const TextStyle(fontSize: 16),
                ),
              const SizedBox(height: 8),
              Text(_proposalText(proposal)),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (_canApply)
                    TextButton(
                      onPressed: _loading ? null : _apply,
                      child: const Text('Apply'),
                    ),
                  TextButton(
                    onPressed: _loading ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ] else ...[
              const Text(
                'What should change?',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 4),
            ],
            const Text(
              'Examples',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            for (final example in _aiEditExamples)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => _fillExample(example),
                  child: Text(example),
                ),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _instructionController,
              decoration: const InputDecoration(
                hintText: 'Add a dinner near the hotel on day 2',
              ),
              minLines: 2,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _propose(),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _loading ? null : _propose,
                child: const Text('Propose'),
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlanDayReviewItem {
  bool included;
  String type;
  final String location;
  final String hoursNote;
  final String transitNote;
  final TextEditingController name;
  final TextEditingController duration;
  DateTime? start;
  DateTime? end;

  _PlanDayReviewItem({
    required this.type,
    required this.location,
    required String name,
    required int durationMinutes,
    this.hoursNote = '',
    this.transitNote = '',
    this.start,
    this.end,
  })  : included = true,
        name = TextEditingController(text: name),
        duration = TextEditingController(text: durationMinutes.toString());

  void dispose() {
    name.dispose();
    duration.dispose();
  }
}

class _PlanDaySheet extends StatefulWidget {
  final String planId;
  final String planTimeZone;
  final String timeFormat;

  const _PlanDaySheet({
    required this.planId,
    required this.planTimeZone,
    required this.timeFormat,
  });

  @override
  State<_PlanDaySheet> createState() => _PlanDaySheetState();
}

class _PlanDaySheetState extends State<_PlanDaySheet> {
  final _descriptionController = TextEditingController();
  final _followUpController = TextEditingController();
  final List<_PlanDayReviewItem> _items = [];
  var _loading = false;
  String? _waiting;
  String? _error;
  DateTime? _startTime;
  String? _dayZone;
  Timer? _waitTimer;
  Timer? _timeoutTimer;
  var _waitElapsed = 0;
  var _callId = 0;
  List<String> _waitSteps = planDayProposeSteps;

  @override
  void dispose() {
    _callId += 1;
    _stopWaiting();
    _descriptionController.dispose();
    _followUpController.dispose();
    _clearItems();
    super.dispose();
  }

  void _startWaiting(List<String> steps, int callId) {
    _stopWaiting();
    _waitSteps = steps;
    _waitElapsed = 0;
    _waiting = planDayWaitLabel(steps, 0);
    _waitTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_loading || callId != _callId) return;
      setState(() {
        _waitElapsed += 1;
        _waiting = planDayWaitLabel(_waitSteps, _waitElapsed);
      });
    });
    _timeoutTimer = Timer(const Duration(seconds: planDayTimeoutSeconds), () {
      if (!mounted || !_loading || callId != _callId) return;
      _callId += 1;
      _stopWaiting();
      setState(() {
        _loading = false;
        _waiting = null;
        _error = planDayTimeoutMessage;
      });
    });
  }

  void _stopWaiting() {
    _waitTimer?.cancel();
    _waitTimer = null;
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
  }

  bool _callStillOpen(int callId) => mounted && callId == _callId;

  void _clearItems() {
    for (final item in _items) {
      item.dispose();
    }
    _items.clear();
  }

  String get _planZone {
    final named = (_dayZone ?? widget.planTimeZone).trim();
    return named.isEmpty ? 'UTC' : named;
  }

  String _planDayFailure(PlanDayProposal result) {
    return planDayFailureMessage(error: result.error, status: result.status);
  }

  String _startLabel() {
    final start = _startTime;
    if (start == null) return 'Choose start time';
    final clock = clockInZone(start, _planZone);
    final month = clock.month.toString().padLeft(2, '0');
    final day = clock.day.toString().padLeft(2, '0');
    final date = dateMoreThanTwelveMonthsAhead(
      year: clock.year,
      month: clock.month,
      day: clock.day,
      planTimeZone: widget.planTimeZone,
    )
        ? '$month/$day/${twoDigitYear(clock.year)}'
        : '$month/$day';
    return '$date  ${formatClock(clock.hour, clock.minute, widget.timeFormat)}';
  }

  String _clockLabel(DateTime? instant) {
    if (instant == null) return 'not set';
    return itineraryClockLabel(
      instant,
      _planZone,
      timeFormat: widget.timeFormat,
      planTimeZone: widget.planTimeZone,
    );
  }

  void _rechainTimes() {
    final clocks = chainPlanDayClocks(
      dayStart: _startTime,
      items: [
        for (final item in _items)
          PlanDayClockInput(
            included: item.included,
            durationMinutes: int.tryParse(item.duration.text.trim()),
          ),
      ],
    );
    for (var index = 0; index < _items.length; index++) {
      _items[index].start = clocks[index]?.start;
      _items[index].end = clocks[index]?.end;
    }
  }

  void _addReviewItems(List<PlanDayActivity> activities) {
    for (final activity in activities) {
      final type = activityTypes.contains(activity.type)
          ? activity.type
          : 'activity';
      _items.add(
        _PlanDayReviewItem(
          type: type,
          location: activity.location,
          name: activity.name,
          durationMinutes: activity.durationMinutes,
          hoursNote: activity.hoursNote,
          transitNote: activity.transitNote,
          start: activity.startTime,
          end: activity.endTime,
        ),
      );
    }
    _rechainTimes();
  }

  Future<void> _propose() async {
    if (_loading) return;
    final description = _descriptionController.text.trim();
    if (description.isEmpty) {
      setState(() => _error = 'Enter a description');
      return;
    }
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final callId = ++_callId;
    setState(() {
      _loading = true;
      _error = null;
      _startWaiting(planDayProposeSteps, callId);
    });
    final result = await planProvider.proposePlanDay(
      planId: widget.planId,
      description: description,
      token: userProvider.token,
    );
    if (!_callStillOpen(callId)) return;
    _stopWaiting();
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      if (result.error == 'Insufficient AI credits') {
        setState(() {
          _loading = false;
          _waiting = null;
          _error = 'Not enough AI credits.';
        });
        return;
      }
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to use AI.',
        token: userProvider.token,
      );
      if (!_callStillOpen(callId)) return;
      setState(() {
        _loading = false;
        _waiting = null;
      });
      return;
    }
    if (result.status != 200 || result.activities.isEmpty) {
      setState(() {
        _loading = false;
        _waiting = null;
        _error = _planDayFailure(result);
      });
      return;
    }
    setState(() {
      _loading = false;
      _waiting = null;
      _error = null;
      _startTime = result.defaultStart;
      _dayZone = result.timeZone ?? _dayZone;
      _clearItems();
      _addReviewItems(result.activities);
    });
  }

  void _showProposal(PlanDayProposal result) {
    _stopWaiting();
    setState(() {
      _loading = false;
      _waiting = null;
      _error = null;
      _startTime = result.defaultStart ?? _startTime;
      _dayZone = result.timeZone ?? _dayZone;
      _clearItems();
      _addReviewItems(result.activities);
    });
  }

  List<PlanDayActivity>? _currentProposal() {
    final current = <PlanDayActivity>[];
    for (final item in _items) {
      final name = item.name.text.trim();
      final minutes = int.tryParse(item.duration.text.trim());
      if (name.isEmpty || minutes == null || minutes < 0) return null;
      current.add(
        PlanDayActivity(
          type: item.type,
          name: name,
          location: item.location,
          durationMinutes: minutes,
          startTime: item.start,
          endTime: item.end,
        ),
      );
    }
    return current;
  }

  Future<void> _refine() async {
    if (_loading || _items.isEmpty) return;
    final instruction = _followUpController.text.trim();
    if (instruction.isEmpty) {
      setState(() => _error = 'Enter an adjustment');
      return;
    }
    final current = _currentProposal();
    if (current == null || current.isEmpty) {
      setState(() => _error = 'Each activity needs a name and duration');
      return;
    }
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final callId = ++_callId;
    setState(() {
      _loading = true;
      _error = null;
      _startWaiting(planDayRefineSteps, callId);
    });
    final result = await planProvider.refinePlanDay(
      planId: widget.planId,
      instruction: instruction,
      activities: current,
      startTime: _startTime,
      token: userProvider.token,
    );
    if (!_callStillOpen(callId)) return;
    _stopWaiting();
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      if (result.error == 'Insufficient AI credits') {
        setState(() {
          _loading = false;
          _waiting = null;
          _error = 'Not enough AI credits.';
        });
        return;
      }
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to use AI.',
        token: userProvider.token,
      );
      if (!_callStillOpen(callId)) return;
      setState(() {
        _loading = false;
        _waiting = null;
      });
      return;
    }
    if (result.status != 200 || result.activities.isEmpty) {
      setState(() {
        _loading = false;
        _waiting = null;
        _error = _planDayFailure(result);
      });
      return;
    }
    _followUpController.clear();
    _showProposal(result);
  }

  Future<void> _pickStart() async {
    if (_loading) return;
    final picked = await _pickStartTime(
      context,
      label: 'Start',
      instant: _startTime,
      zone: _planZone,
      planTimeZone: _planZone,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _startTime = picked.toUtc();
      _rechainTimes();
    });
  }

  Future<void> _insert() async {
    if (_loading || _items.isEmpty) return;
    final start = _startTime;
    if (start == null) {
      setState(() => _error = 'Choose a start time');
      return;
    }
    final accepted = <PlanDayActivity>[];
    for (final item in _items) {
      if (!item.included) continue;
      final name = item.name.text.trim();
      final minutes = int.tryParse(item.duration.text.trim());
      if (name.isEmpty || minutes == null || minutes < 0) {
        setState(() => _error = 'Each activity needs a name and duration');
        return;
      }
      accepted.add(
        PlanDayActivity(
          type: item.type,
          name: name,
          location: item.location,
          durationMinutes: minutes,
          startTime: item.start,
          endTime: item.end,
        ),
      );
    }
    if (accepted.isEmpty) {
      setState(() => _error = 'Choose at least one activity');
      return;
    }
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    setState(() {
      _loading = true;
      _waiting = 'Inserting…';
      _error = null;
    });
    final result = await planProvider.insertPlanDay(
      planId: widget.planId,
      startTime: start,
      activities: accepted,
      token: userProvider.token,
      timeZone: _planZone,
    );
    if (!mounted) return;
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      setState(() => _loading = false);
      return;
    }
    if (result.status != 201) {
      setState(() {
        _loading = false;
        _error = result.error ?? 'Could not insert the day';
      });
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetHeading(context, 'Plan a day'),
            const SizedBox(height: 12),
            const Text(
              'Describe the day',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _descriptionController,
              enabled: !_loading,
              decoration: const InputDecoration(
                hintText:
                    'Day from Shangri-La Sydney to Featherdale Wildlife Park then Three Sisters, include trains and walking',
              ),
              minLines: 2,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _propose(),
            ),
            const SizedBox(height: 8),
            const Text('A successful proposal or adjustment costs 1 AI credit.'),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _loading ? null : _propose,
                child: const Text('Propose'),
              ),
            ),
            if (_items.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Review the activities',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 8),
              for (var index = 0; index < _items.length; index++)
                _reviewRow(index),
              const SizedBox(height: 8),
              TextField(
                controller: _followUpController,
                enabled: !_loading,
                decoration: const InputDecoration(
                  hintText: 'Adjust the plan…',
                ),
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _refine(),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _loading ? null : _refine,
                  child: const Text('Adjust'),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _loading ? null : _pickStart,
                  child: Text('Start: ${_startLabel()}'),
                ),
              ),
              Row(
                children: [
                  TextButton(
                    onPressed: _loading ? null : _insert,
                    child: const Text('Insert'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ],
            if (_loading) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text(
                _waiting ?? planDayWaitLabel(planDayProposeSteps, 0),
                key: const ValueKey('plan-day-wait'),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _reviewRow(int index) {
    final item = _items[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Checkbox(
                value: item.included,
                onChanged: _loading
                    ? null
                    : (checked) {
                        setState(() {
                          item.included = checked == true;
                          _rechainTimes();
                        });
                      },
              ),
              Expanded(
                child: TextField(
                  controller: item.name,
                  enabled: !_loading,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
              ),
            ],
          ),
          if (item.location.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 48, top: 4),
              child: Text(item.location),
            ),
          if (item.hoursNote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 48, top: 4),
              child: Text(
                item.hoursNote,
                key: ValueKey('plan-day-hours|$index'),
              ),
            ),
          if (item.transitNote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 48, top: 4),
              child: Text(
                item.transitNote,
                key: ValueKey('plan-day-transit|$index'),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(left: 48, top: 4),
            child: Text(
              'Start: ${_clockLabel(item.start)}',
              key: ValueKey('plan-day-start|$index'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 48, top: 2),
            child: Text(
              'End: ${_clockLabel(item.end)}',
              key: ValueKey('plan-day-end|$index'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 48, top: 8),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('plan-day-type|$index|${item.type}'),
                    initialValue: item.type,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Type'),
                    items: [
                      for (final type in activityTypes)
                        DropdownMenuItem(
                          value: type,
                          child: Text(activityTypeLabel(type)),
                        ),
                    ],
                    onChanged: _loading
                        ? null
                        : (value) {
                            if (value == null) return;
                            setState(() => item.type = value);
                          },
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: item.duration,
                    enabled: !_loading,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Minutes',
                    ),
                    onChanged: (_) => setState(_rechainTimes),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _noticeReadError =
    'Could not read the airline notice (timeout or no flight details found).';

String airlineNoticeWaitLabel(int elapsedSeconds) {
  var shown = elapsedSeconds;
  if (shown < 0) shown = 0;
  if (shown > airlineNoticeExtractTimeoutSeconds) {
    shown = airlineNoticeExtractTimeoutSeconds;
  }
  return 'Reading notice… ${shown}s / ${airlineNoticeExtractTimeoutSeconds}s';
}

class AirlineNoticeWaitDialog extends StatefulWidget {
  const AirlineNoticeWaitDialog({super.key});

  @override
  State<AirlineNoticeWaitDialog> createState() =>
      _AirlineNoticeWaitDialogState();
}

class _AirlineNoticeWaitDialogState extends State<AirlineNoticeWaitDialog> {
  var _elapsed = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_elapsed < airlineNoticeExtractTimeoutSeconds) _elapsed += 1;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        content: Text(airlineNoticeWaitLabel(_elapsed)),
      ),
    );
  }
}

String _airlineNoticeClock(String raw, {String timeFormat = '24'}) {
  final match = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$',
  ).firstMatch(raw.trim());
  if (match == null) return raw.trim();
  const months = [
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
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final year = match.group(1);
  final hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  if (month < 1 || month > 12 || hour > 23 || minute > 59) return raw.trim();
  return '${months[month - 1]} $day, $year ${formatClock(hour, minute, timeFormat)}';
}

String _airlineNoticeText(Map<String, dynamic> item, String key) {
  return (item[key] ?? '').toString().trim();
}

String _airlineNoticeRoute(Map<String, dynamic> item) {
  final number = _airlineNoticeText(item, 'flightNumber');
  final origin = _airlineNoticeText(item, 'origin');
  final destination = _airlineNoticeText(item, 'destination');
  final places = [
    if (origin.isNotEmpty) origin,
    if (destination.isNotEmpty) destination,
  ].join(' to ');
  if (number.isEmpty) return places;
  if (places.isEmpty) return number;
  return '$number $places';
}

String _airlineNoticeSpan(Map<String, dynamic> item, {String timeFormat = '24'}) {
  final start = _airlineNoticeClock(
    _airlineNoticeText(item, 'start'),
    timeFormat: timeFormat,
  );
  final end = _airlineNoticeClock(
    _airlineNoticeText(item, 'end'),
    timeFormat: timeFormat,
  );
  if (start.isEmpty) return end;
  if (end.isEmpty) return start;
  return '$start - $end';
}

String _airlineNoticeConfirmation(Map<String, dynamic> item) {
  final code = _airlineNoticeText(item, 'bookingReference');
  if (code.isEmpty) return '';
  return 'Confirmation / Booking Reference $code';
}

String _airlineNoticeDetail(
  Map<String, dynamic> item, {
  String timeFormat = '24',
}) {
  final lines = <String>[
    _airlineNoticeRoute(item),
    _airlineNoticeSpan(item, timeFormat: timeFormat),
    _airlineNoticeConfirmation(item),
    _airlineNoticeText(item, 'reason'),
  ].where((line) => line.isNotEmpty);
  return lines.join('\n');
}

class _AirlineNoticeSheet extends StatefulWidget {
  final String planId;
  final String timeFormat;

  const _AirlineNoticeSheet({
    required this.planId,
    this.timeFormat = '24',
  });

  @override
  State<_AirlineNoticeSheet> createState() => _AirlineNoticeSheetState();
}

class _AirlineNoticeSheetState extends State<_AirlineNoticeSheet> {
  final _textController = TextEditingController();
  var _loading = false;
  String? _error;
  String? _note;
  List<Map<String, dynamic>> _updates = const [];
  List<Map<String, dynamic>> _dateOptions = const [];
  List<String?> _dateChoice = const [];
  List<Map<String, dynamic>> _unmatched = const [];
  List<bool> _selected = const [];

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  bool get _canApply {
    for (final checked in _selected) {
      if (checked) return true;
    }
    for (final choice in _dateChoice) {
      if (choice != null && choice.isNotEmpty) return true;
    }
    return false;
  }

  void _clearProposals() {
    if (_updates.isEmpty &&
        _dateOptions.isEmpty &&
        _unmatched.isEmpty &&
        _note == null) {
      return;
    }
    setState(() {
      _updates = const [];
      _dateOptions = const [];
      _dateChoice = const [];
      _unmatched = const [];
      _selected = const [];
      _note = null;
    });
  }

  void _chooseDateTarget(int index, String? activityId) {
    setState(() {
      final next = List<String?>.from(_dateChoice);
      while (next.length < _dateOptions.length) {
        next.add(null);
      }
      final chosen = activityId != null && activityId.isNotEmpty
          ? activityId
          : null;
      for (var other = 0; other < next.length; other++) {
        if (other != index && chosen != null && next[other] == chosen) {
          next[other] = null;
        }
      }
      if (index < next.length) next[index] = chosen;
      _dateChoice = next;
    });
  }

  List<Map<String, dynamic>> _chosenUpdates() {
    final chosen = <Map<String, dynamic>>[];
    final used = <String>{};
    for (var index = 0; index < _updates.length; index++) {
      if (index >= _selected.length || !_selected[index]) continue;
      chosen.add(_updates[index]);
      final id = _airlineNoticeText(_updates[index], 'activityId');
      if (id.isNotEmpty) used.add(id);
    }
    for (var index = 0; index < _dateOptions.length; index++) {
      if (index >= _dateChoice.length) continue;
      final id = _dateChoice[index] ?? '';
      if (id.isEmpty || used.contains(id)) continue;
      used.add(id);
      final option = _dateOptions[index];
      chosen.add({
        'activityId': id,
        'reason': 'Schedule change',
        'flightNumber': _airlineNoticeText(option, 'flightNumber'),
        'origin': _airlineNoticeText(option, 'origin'),
        'destination': _airlineNoticeText(option, 'destination'),
        'start': _airlineNoticeText(option, 'start'),
        'end': _airlineNoticeText(option, 'end'),
        'bookingReference': _airlineNoticeText(option, 'bookingReference'),
      });
    }
    return chosen;
  }

  Future<void> _find() async {
    if (_loading) return;
    final text = _textController.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Paste the airline notice');
      return;
    }
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    setState(() {
      _loading = true;
      _error = null;
      _note = null;
    });
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const AirlineNoticeWaitDialog(),
    );
    navigator.push(route);
    final AirlineNoticeMatch result;
    try {
      result = await planProvider.matchAirlineNotice(
        planId: widget.planId,
        text: text,
        token: userProvider.token,
      );
    } finally {
      if (route.isActive) navigator.removeRoute(route);
    }
    if (!mounted) return;
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to use AI.',
        token: userProvider.token,
      );
      setState(() => _loading = false);
      return;
    }
    if (result.status != 200) {
      setState(() {
        _loading = false;
        _error = result.error ?? 'Could not read the airline notice';
        _updates = const [];
        _dateOptions = const [];
        _dateChoice = const [];
        _unmatched = const [];
        _selected = const [];
      });
      return;
    }
    if (result.noticeError.isNotEmpty) {
      setState(() {
        _loading = false;
        _error = _noticeReadError;
        _updates = const [];
        _dateOptions = const [];
        _dateChoice = const [];
        _unmatched = const [];
        _selected = const [];
        _note = null;
      });
      return;
    }
    setState(() {
      _loading = false;
      _error = null;
      _updates = result.updates;
      _dateOptions = result.dateOptions;
      _dateChoice = List<String?>.filled(result.dateOptions.length, null);
      _unmatched = result.unmatched;
      _selected = List<bool>.filled(result.updates.length, true);
      _note = result.updates.isEmpty && result.dateOptions.isEmpty
          ? (result.message.isEmpty ? 'No matching flights' : result.message)
          : null;
    });
  }

  Future<void> _apply() async {
    if (_loading || !_canApply) return;
    final chosen = _chosenUpdates();
    if (chosen.isEmpty) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await planProvider.applyAirlineNotice(
      planId: widget.planId,
      updates: chosen,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      setState(() => _loading = false);
      return;
    }
    if (result.status != 200) {
      setState(() {
        _loading = false;
        _error = result.error ?? 'Could not update the flights';
      });
      return;
    }
    Navigator.pop(context, true);
  }

  List<Map<String, dynamic>> _dateCandidates(Map<String, dynamic> option) {
    final raw = option['candidates'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    var width = screenWidth - 80;
    if (width < 300) width = screenWidth - 32;
    if (width > 560) width = 560;
    final reviewReady = _updates.isNotEmpty || _dateOptions.isNotEmpty;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: _sheetHeading(context, 'Airline notice'),
        content: SizedBox(
          width: width,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Paste an airline notice. Review each flight, then apply the ones you want.',
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _textController,
                  decoration: const InputDecoration(
                    hintText: 'Paste the airline notice',
                  ),
                  minLines: 4,
                  maxLines: 8,
                  onChanged: (_) => _clearProposals(),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _loading ? null : _find,
                    child: const Text('Find updates'),
                  ),
                ),
                if (_note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _note!,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                if (_updates.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (var index = 0; index < _updates.length; index++)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: index < _selected.length && _selected[index],
                      onChanged: _loading
                          ? null
                          : (value) {
                              setState(() {
                                if (index < _selected.length) {
                                  _selected[index] = value ?? false;
                                }
                              });
                            },
                      title: Text(_airlineNoticeRoute(_updates[index])),
                      subtitle: Text(
                        [
                          _airlineNoticeSpan(
                            _updates[index],
                            timeFormat: widget.timeFormat,
                          ),
                          _airlineNoticeConfirmation(_updates[index]),
                          _airlineNoticeText(_updates[index], 'reason'),
                        ].where((line) => line.isNotEmpty).join('\n'),
                      ),
                    ),
                ],
                if (_dateOptions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Other flights on this date',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  for (var index = 0; index < _dateOptions.length; index++) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _airlineNoticeDetail(
                          _dateOptions[index],
                          timeFormat: widget.timeFormat,
                        ),
                      ),
                    ),
                    for (final candidate in _dateCandidates(_dateOptions[index]))
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: index < _dateChoice.length &&
                            _dateChoice[index] ==
                                _airlineNoticeText(candidate, 'activityId'),
                        onChanged: _loading
                            ? null
                            : (value) {
                                final id = _airlineNoticeText(
                                  candidate,
                                  'activityId',
                                );
                                _chooseDateTarget(
                                  index,
                                  value == true ? id : null,
                                );
                              },
                        title: Text(_airlineNoticeRoute(candidate)),
                        subtitle: Text(
                          _airlineNoticeSpan(
                            candidate,
                            timeFormat: widget.timeFormat,
                          ),
                        ),
                      ),
                  ],
                ],
                if (reviewReady)
                  Row(
                    children: [
                      TextButton(
                        onPressed: _loading || !_canApply ? null : _apply,
                        child: const Text('Apply selected'),
                      ),
                      TextButton(
                        onPressed: _loading ? null : () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                if (_unmatched.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Not on this plan',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  for (final item in _unmatched)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _airlineNoticeDetail(
                          item,
                          timeFormat: widget.timeFormat,
                        ),
                      ),
                    ),
                ],
                if (_loading) const LinearProgressIndicator(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OptimizeDaySheet extends StatefulWidget {
  final String planId;
  final List<PlanItineraryDay> days;
  final int initialDay;
  final String planTimeZone;
  final String timeFormat;

  const _OptimizeDaySheet({
    required this.planId,
    required this.days,
    required this.initialDay,
    required this.planTimeZone,
    this.timeFormat = '24',
  });

  @override
  State<_OptimizeDaySheet> createState() => _OptimizeDaySheetState();
}

class _OptimizeDaySheetState extends State<_OptimizeDaySheet> {
  late int _day;
  var _mode = 'tighten';
  var _loading = false;
  var _applying = false;
  var _request = 0;
  String? _error;
  String _summary = '';
  List<Map<String, dynamic>> _changes = const [];

  @override
  void initState() {
    super.initState();
    final known = widget.days.any((day) => day.number == widget.initialDay);
    _day = known ? widget.initialDay : widget.days.first.number;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadProposal();
    });
  }

  bool get _busy => _loading || _applying;

  void _chooseDay(int? value) {
    if (value == null || value == _day || _applying) return;
    setState(() {
      _day = value;
      _changes = const [];
      _summary = '';
      _error = null;
    });
    _loadProposal();
  }

  void _chooseMode(Set<String> next) {
    final mode = next.first;
    if (mode == _mode || _applying) return;
    setState(() {
      _mode = mode;
      _changes = const [];
      _summary = '';
      _error = null;
    });
    _loadProposal();
  }

  Future<void> _loadProposal() async {
    final request = ++_request;
    setState(() => _loading = true);
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final result = await planProvider.proposeOptimizeDay(
      planId: widget.planId,
      day: _day,
      mode: _mode,
      token: userProvider.token,
    );
    if (!mounted || request != _request) return;
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      if (!mounted || request != _request) return;
      setState(() => _loading = false);
      return;
    }
    if (result.status != 200) {
      setState(() {
        _loading = false;
        _error = result.error ?? 'Could not optimize this day';
        _summary = '';
        _changes = const [];
      });
      return;
    }
    setState(() {
      _loading = false;
      _summary = result.summary;
      _changes = result.changes;
      _error = null;
    });
  }

  Future<void> _confirm() async {
    if (_busy || _changes.isEmpty) return;
    final changes = _changes;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    setState(() {
      _applying = true;
      _error = null;
    });
    final result = await planProvider.applyOptimizeDay(
      planId: widget.planId,
      changes: changes,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      if (!mounted) return;
      setState(() => _applying = false);
      return;
    }
    if (result.status != 200) {
      setState(() {
        _applying = false;
        _error = result.error ?? 'Could not update the day';
      });
      if (result.status == 409) await _loadProposal();
      return;
    }
    Navigator.pop(context, true);
  }

  String _activityName(String id) {
    final activities = Provider.of<PlanProvider>(
      context,
      listen: false,
    ).itineraryActivities;
    for (final activity in activities) {
      if (activity.id != id) continue;
      final name = activity.name.trim();
      if (name.isNotEmpty) return name;
    }
    return 'Activity';
  }

  String _clock(Object? value) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) return 'not set';
    return itineraryClockLabel(
      DateTime.tryParse(text),
      widget.planTimeZone,
      timeFormat: widget.timeFormat,
      planTimeZone: widget.planTimeZone,
    );
  }

  String _changeLine(Map<String, dynamic> change) {
    final id = (change['activityId'] ?? '').toString();
    return '${_activityName(id)}: ${_clock(change['oldStart'])}–${_clock(change['oldEnd'])} → ${_clock(change['newStart'])}–${_clock(change['newEnd'])}';
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sheetHeading(context, 'Optimize Day'),
            const SizedBox(height: 12),
            DropdownButton<int>(
              value: _day,
              isExpanded: true,
              items: [
                for (final day in widget.days)
                  DropdownMenuItem<int>(
                    value: day.number,
                    child: Text(day.label),
                  ),
              ],
              onChanged: _applying ? null : _chooseDay,
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'tighten', label: Text('Tighten')),
                ButtonSegment(value: 'buffer', label: Text('Add buffer')),
              ],
              selected: {_mode},
              onSelectionChanged: _applying ? null : _chooseMode,
            ),
            const SizedBox(height: 12),
            if (_summary.isNotEmpty)
              Text(_summary, style: const TextStyle(fontSize: 16)),
            if (_changes.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final change in _changes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(_changeLine(change)),
                ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton(
                  onPressed: _busy || _changes.isEmpty ? null : _confirm,
                  child: const Text('Confirm'),
                ),
                TextButton(
                  onPressed: _applying ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SuggestPlacesSheet extends StatefulWidget {
  final String planId;
  final String location;
  final String destination;
  final String initialType;

  const _SuggestPlacesSheet({
    required this.planId,
    required this.location,
    required this.destination,
    required this.initialType,
  });

  @override
  State<_SuggestPlacesSheet> createState() => _SuggestPlacesSheetState();
}

class _SuggestPlacesSheetState extends State<_SuggestPlacesSheet> {
  final _queryController = TextEditingController();
  String? _type;
  var _loading = false;
  String? _error;
  List<PlaceSuggestion> _places = const [];

  bool get _typeIsFixed =>
      _suggestPlaceTypes.containsKey(widget.initialType.trim().toLowerCase());

  @override
  void initState() {
    super.initState();
    final initial = widget.initialType.trim().toLowerCase();
    if (_suggestPlaceTypes.containsKey(initial)) _type = initial;
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_loading) return;
    final typed = _queryController.text.trim();
    final query = _typeIsFixed
        ? suggestLockedTypeQuery(
            typed: typed,
            activityType: _type,
            location: widget.location,
            destination: widget.destination,
          )
        : suggestSearchQuery(
            typed: typed,
            activityType: _type,
            location: widget.location,
            destination: widget.destination,
          );
    if (query == null) {
      setState(() {
        _places = const [];
        _error = 'Enter what you are looking for or pick a type';
      });
      return;
    }
    final supplied = widget.location.trim();
    final place = supplied.isNotEmpty ? supplied : widget.destination.trim();
    setState(() {
      _loading = true;
      _error = null;
      _places = const [];
    });
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final result = await planProvider.suggestActivityPlaces(
      planId: widget.planId,
      query: query,
      activityType: _type,
      location: _typeIsFixed || typed.isEmpty ? place : widget.location,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (result.status == 401) {
      Navigator.pop(context, 'unauthorized');
      return;
    }
    if (result.status == 402) {
      setState(() {
        _loading = false;
        _places = result.places;
        _error = null;
      });
      if (result.error == 'Insufficient AI credits') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Not enough AI credits.')),
        );
        return;
      }
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to use AI.',
        token: userProvider.token,
      );
      return;
    }
    if (result.status != 200) {
      setState(() {
        _loading = false;
        _error = result.error ?? 'Could not suggest places';
      });
      return;
    }
    setState(() {
      _loading = false;
      _places = result.places;
      _error = result.places.isEmpty ? 'No places found' : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Suggest a place',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text(
              'What are you looking for?',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _queryController,
              decoration: const InputDecoration(
                hintText: 'Type a place or a kind of place',
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 8),
            if (!_typeIsFixed) ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final entry in _suggestPlaceTypes.entries)
                    FilterChip(
                      label: Text(entry.value),
                      selected: _type == entry.key,
                      onSelected: (selected) {
                        setState(() => _type = selected ? entry.key : null);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _loading ? null : _search,
                child: const Text('Find places'),
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            Expanded(
              child: ListView(
                children: [
                  for (final place in _places)
                    ListTile(
                      title: Text(place.name),
                      subtitle: Text(_suggestionLines(place)),
                      onTap: () => Navigator.pop(context, place),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _suggestionLines(PlaceSuggestion place) {
    return suggestionListSubtitle(
      address: place.address,
      summary: place.summary,
    );
  }
}

enum _ActivityLeaveChoice { save, stay, discard }

class _AddLinkDialog extends StatefulWidget {
  final Future<String> Function(String url) lookupTitle;

  const _AddLinkDialog({required this.lookupTitle});

  @override
  State<_AddLinkDialog> createState() => _AddLinkDialogState();
}

class _AddLinkDialogState extends State<_AddLinkDialog> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  bool _lookedUp = false;
  bool _fetching = false;
  String? _problem;

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _problem = 'Enter a URL');
      return;
    }
    setState(() {
      _fetching = true;
      _problem = null;
    });
    final title = await widget.lookupTitle(url);
    if (!mounted) return;
    _titleController.text = title;
    setState(() {
      _fetching = false;
      _lookedUp = true;
    });
  }

  void _add() {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _problem = 'Enter a URL');
      return;
    }
    Navigator.pop(
      context,
      UrlLink(linkUrl: url, linkTitle: _titleController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add link'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('add-link-url'),
            controller: _urlController,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'URL', isDense: true),
            onSubmitted: _lookedUp ? null : (_) => _lookup(),
          ),
          if (_lookedUp) ...[
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('add-link-title'),
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Title',
                isDense: true,
              ),
            ),
          ],
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _problem!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _fetching
              ? null
              : () {
                  if (!_lookedUp) {
                    _lookup();
                    return;
                  }
                  _add();
                },
          child: Text(_lookedUp ? 'Add' : 'Look up title'),
        ),
      ],
    );
  }
}

class ActivityFormDialog extends StatefulWidget {
  final String title;
  final String actionLabel;
  final Activity? activity;
  final String? planId;
  final String planTimeZone;
  final String planDestination;
  final DateTime? initialStart;
  final DateTime? initialEnd;
  final DateTime? chainStart;
  final DateTime? aboveInstant;
  final DateTime? fallbackStart;
  final String? priorEndZone;
  final String priorDestinationPlaceId;
  final String priorDestinationName;
  final bool eventPlan;
  final String roomLabel;
  final bool detailsRichText;
  final String timeFormat;
  final bool readOnly;
  final Future<String> Function(String url)? linkTitleFetcher;

  const ActivityFormDialog({
    super.key,
    required this.title,
    required this.actionLabel,
    this.readOnly = false,
    this.linkTitleFetcher,
    this.activity,
    this.planId,
    this.planTimeZone = '',
    this.planDestination = '',
    this.eventPlan = false,
    this.roomLabel = 'Room',
    this.detailsRichText = false,
    this.timeFormat = '24',
    this.initialStart,
    this.initialEnd,
    this.chainStart,
    this.aboveInstant,
    this.fallbackStart,
    this.priorEndZone,
    this.priorDestinationPlaceId = '',
    this.priorDestinationName = '',
  });

  bool get isScreen => activity != null;

  @override
  State<ActivityFormDialog> createState() => ActivityFormDialogState();
}

class ActivityFormDialogState extends State<ActivityFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _durationController;
  late final TextEditingController _durationDaysController;
  late final TextEditingController _durationHoursController;
  late final TextEditingController _durationMinutesPartController;
  late final TextEditingController _locationController;
  late final TextEditingController _googlePlaceIdController;
  late final TextEditingController _detailsController;
  late final TextEditingController _bookingReferenceController;
  late final TextEditingController _serviceProviderController;
  late final TextEditingController _originController;
  late final TextEditingController _originCodeController;
  late final TextEditingController _destinationController;
  late final TextEditingController _destinationCodeController;
  late final TextEditingController _flightNumberController;
  late final TextEditingController _airlineController;
  bool _airlineOverridden = false;
  late final TextEditingController _departGateController;
  late final TextEditingController _departBaggageController;
  late final TextEditingController _arriveGateController;
  late final TextEditingController _arriveBaggageController;
  late final TextEditingController _shuttleOriginController;
  late final TextEditingController _shuttleOriginCountryController;
  late final TextEditingController _shuttleDestinationController;
  late final TextEditingController _legDurationController;
  late final TextEditingController _costController;
  late String _costType;
  List<UrlLink> _urlLinks = const [];
  String _selectedPlaceName = '';
  String _locationFromPlace = '';
  late final TextEditingController _gateController;
  late final TextEditingController _baggageController;
  late final TextEditingController _roomController;
  late bool _ignoreOverlaps;
  late final TextEditingController _breakoutRoomController;
  late String _type;
  late String _startZone;
  late String _endZone;
  bool _endZoneCustom = false;
  bool _startZonePicked = false;
  bool _endZonePicked = false;
  String _placeZone = '';
  DateTime? _start;
  DateTime? _end;
  bool _startChanged = false;
  bool _endChanged = false;
  bool _askingToLeave = false;
  bool _timesOverridden = false;
  bool _typeDialogOpen = false;
  String? _error;
  bool _placeSelectBusy = false;
  String _originGooglePlaceId = '';
  String _destinationGooglePlaceId = '';
  String _originMatchedText = '';
  String _destinationMatchedText = '';
  final Set<String> _ferrySettledPairs = {};
  String _ferryLookupPair = '';
  int _ferryLookupGeneration = 0;
  late String _openedForm;
  final List<_ExtraLeg> _extraLegs = [];
  final List<_ExtraLeg> _retiredLegs = [];

  String _storedDurationText(Activity? activity) {
    if (activity == null) return '';
    final stored = activity.duration?.inMinutes;
    if (stored != null) return stored.toString();
    final start = activity.startTime;
    final end = activity.endTime;
    if (start == null || end == null) return '';
    return end.difference(start).inMinutes.toString();
  }

  @override
  void initState() {
    super.initState();
    final activity = widget.activity;
    _nameController = TextEditingController(text: activity?.name ?? '');
    _start = activity?.startTime ?? widget.chainStart ?? widget.initialStart;
    _end = activity?.endTime;
    if (activity != null &&
        activity.startTime == null &&
        activity.duration == null &&
        activity.endTime == null) {
      _end = widget.chainStart;
    } else if (activity != null &&
        activity.endTime == null &&
        activity.duration != null &&
        _start != null) {
      _end = _start!.add(activity.duration!);
    } else if (activity == null) {
      _end = widget.initialEnd;
    }
    _durationController = TextEditingController(text: _storedDurationText(activity));
    _durationDaysController = TextEditingController();
    _durationHoursController = TextEditingController();
    _durationMinutesPartController = TextEditingController();
    _locationController = TextEditingController(text: activity?.location ?? '');
    _googlePlaceIdController = TextEditingController(
      text: activity?.googlePlaceId ?? '',
    );
    _selectedPlaceName = '';
    _locationFromPlace = (activity?.googlePlaceId ?? '').trim().isEmpty
        ? ''
        : (activity?.location ?? '');
    _detailsController = TextEditingController(text: activity?.details ?? '');
    _bookingReferenceController = TextEditingController(
      text: (activity?.bookingReference ?? '').trim(),
    );
    _serviceProviderController = TextEditingController(
      text: activity?.serviceProvider ?? '',
    );
    _type = activity == null ? '' : _storedActivityType(activity);
    _urlLinks = [
      for (final link in activity?.urlLinks ?? const <UrlLink>[])
        UrlLink(
          linkName: link.linkName,
          linkUrl: link.linkUrl,
          linkTitle: link.linkTitle,
        ),
    ];
    _originController = TextEditingController();
    _originCodeController = TextEditingController();
    _destinationController = TextEditingController();
    _destinationCodeController = TextEditingController();
    _flightNumberController = TextEditingController();
    _airlineController = TextEditingController();
    _departGateController = TextEditingController();
    _departBaggageController = TextEditingController();
    _arriveGateController = TextEditingController();
    _arriveBaggageController = TextEditingController();
    _shuttleOriginController = TextEditingController(text: activity?.origin ?? '');
    _shuttleOriginCountryController = TextEditingController(
      text: activity?.originCountry ?? '',
    );
    _shuttleDestinationController = TextEditingController(
      text: activity?.destination ?? '',
    );
    _originGooglePlaceId = (activity?.originGooglePlaceId ?? '').trim();
    _destinationGooglePlaceId = (activity?.destinationGooglePlaceId ?? '').trim();
    _originMatchedText = _originGooglePlaceId.isEmpty
        ? ''
        : (activity?.origin ?? '');
    _destinationMatchedText = _destinationGooglePlaceId.isEmpty
        ? ''
        : (activity?.destination ?? '');
    if (activity != null &&
        _storedTypeKey(_type) == 'ferry' &&
        _originGooglePlaceId.isNotEmpty &&
        _destinationGooglePlaceId.isNotEmpty &&
        _originGooglePlaceId != _destinationGooglePlaceId) {
      _ferrySettledPairs.add(_ferryPairKey());
    }
    _legDurationController = TextEditingController();
    _costController = TextEditingController(text: _costBoxText(activity?.cost));
    _costType = _storedCostType(activity);
    _gateController = TextEditingController(text: activity?.gate ?? '');
    _baggageController = TextEditingController(text: activity?.baggageClaim ?? '');
    _roomController = TextEditingController(text: activity?.roomNumber ?? '');
    _ignoreOverlaps = activity?.ignoreOverlaps == true;
    _breakoutRoomController = TextEditingController(
      text: activity?.roomName ?? '',
    );
    if (activity == null) {
      final zones = resolveActivityZones(
        placeZone: _placeZone,
        priorEndZone: widget.priorEndZone,
        planZone: widget.planTimeZone,
      );
      _startZone = zones.startZone;
      _endZone = zones.endZone;
      _startZonePicked = false;
      _endZonePicked = false;
      _endZoneCustom = false;
    } else {
      _startZone = _openingStartZone(activity);
      _endZone = _openingEndZone(activity, _startZone);
      _startZonePicked = true;
      _endZonePicked = true;
      _endZoneCustom = _endZone != _startZone;
    }
    _loadStoredLegs(activity);
    if (!_usesFlightFields) {
      final minutes = _wholeMinutes(_durationController.text);
      if (_start != null && minutes != null) {
        final opened = openActivityTimes(
          start: _start,
          durationMinutes: minutes,
        );
        if (activity != null && !_sameUtcMinute(_end, opened.end)) {
          _endChanged = true;
        }
        _end = opened.end;
      }
    }
    _mirrorDurationParts();
    _openedForm = _formSignature();
    if (_usesFlightFields) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ensureAirports();
        _ensureAirlines();
      });
    } else if (widget.activity == null && !widget.readOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openTypeDialog();
      });
    }
  }

  bool get _typeChosen => _type.trim().isNotEmpty;

  String get _formTitle {
    if (widget.readOnly) return widget.title;
    if (!_typeChosen) return widget.activity == null ? 'New' : 'Edit';
    final name = activityTypeLabel(_type);
    return widget.activity == null ? 'New ($name)' : 'Edit ($name)';
  }

  Future<void> _openTypeDialog() async {
    if (!mounted || widget.readOnly || _typeDialogOpen) return;
    _typeDialogOpen = true;
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _ActivityTypeDialog(
        current: _typeChosen ? _type : null,
        types: activityTypeChoices(_type.isEmpty ? 'activity' : _type),
      ),
    );
    if (!mounted) return;
    _typeDialogOpen = false;
    if (picked == null) {
      if (widget.activity == null) Navigator.of(context).pop();
      return;
    }
    _selectActivityType(picked);
  }

  void _selectActivityType(String value) {
    final previous = _type;
    // Create opens with no type. That required pick is the loaded form,
    // so backing out before any other edit does not count as a change.
    final openingType =
        widget.activity == null && previous.isEmpty && !_formChanged();
    if (value != previous && previous.isNotEmpty) {
      _moveEndpointPair(previous, value);
    }
    if (!_typeKeepsEndpointPlaceIds(value)) _clearEndpointPlaceIds();
    setState(() {
      _type = value;
      if (widget.activity == null &&
          value == 'boating' &&
          previous != 'boating') {
        _applyBoatingCreateTimes();
      }
      if (widget.activity == null &&
          value == 'ferry' &&
          previous != 'ferry') {
        _applyFerryCreateTimes();
        _applyFerryOriginFromPrior();
      }
      if (value != previous) _timesOverridden = false;
      _error = null;
    });
    if (openingType) _acceptOpenedForm();
    if (_storedTypeKey(value) == 'ferry') _maybeLookupFerryDuration();
    if (value == 'flight') {
      _ensureAirports();
      _ensureAirlines();
    }
  }

  bool _sameUtcMinute(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == null && b == null;
    return a.toUtc().millisecondsSinceEpoch ~/ 60000 ==
        b.toUtc().millisecondsSinceEpoch ~/ 60000;
  }

  ActivityTimeDraft _timeDraft() {
    return ActivityTimeDraft(
      start: _start,
      end: _end,
      durationMinutes: _wholeMinutes(_durationController.text),
    );
  }

  bool get _durationShowsDays {
    final minutes = _wholeMinutes(_durationController.text);
    return minutes != null && minutes > 24 * 60;
  }

  void _setDurationPartText(int minutes) {
    final sign = minutes < 0 ? -1 : 1;
    final absMinutes = minutes.abs();
    if (absMinutes > 24 * 60) {
      final days = absMinutes ~/ (24 * 60);
      final rest = absMinutes % (24 * 60);
      _durationDaysController.text = '${sign * days}';
      _durationHoursController.text = '${rest ~/ 60}';
      _durationMinutesPartController.text = '${rest % 60}';
      return;
    }
    _durationDaysController.clear();
    _durationHoursController.text = '${sign * (absMinutes ~/ 60)}';
    _durationMinutesPartController.text = '${absMinutes % 60}';
  }

  void _mirrorDurationParts() {
    final text = _durationController.text.trim();
    if (text.isEmpty) {
      _durationDaysController.clear();
      _durationHoursController.clear();
      _durationMinutesPartController.clear();
      return;
    }
    final minutes = int.tryParse(text);
    if (minutes == null) return;
    _setDurationPartText(minutes);
  }

  void _setDurationFields(int? minutes) {
    if (minutes == null) {
      _durationController.clear();
      _durationDaysController.clear();
      _durationHoursController.clear();
      _durationMinutesPartController.clear();
      return;
    }
    _durationController.text = '$minutes';
    _setDurationPartText(minutes);
  }

  String _formToken(String value) => '${value.length}:$value;';

  String _clockToken(DateTime? value) {
    if (value == null) return _formToken('');
    return _formToken(value.toUtc().microsecondsSinceEpoch.toString());
  }

  /// Values that would be saved. Zone abbreviations and the location italic
  /// flag are display-only and are left out.
  String _formSignature() {
    final parts = <String>[
      _formToken(_nameController.text),
      _formToken(_durationController.text),
      _formToken(_locationController.text),
      _formToken(_googlePlaceIdController.text),
      _formToken(_detailsController.text),
      _formToken(_bookingReferenceController.text),
      _formToken(_serviceProviderController.text),
      _formToken(_originController.text),
      _formToken(_originCodeController.text),
      _formToken(_destinationController.text),
      _formToken(_destinationCodeController.text),
      _formToken(_flightNumberController.text),
      _formToken(_shuttleOriginController.text),
      _formToken(_originGooglePlaceId),
      _formToken(_shuttleOriginCountryController.text),
      _formToken(_shuttleDestinationController.text),
      _formToken(_destinationGooglePlaceId),
      _formToken(_legDurationController.text),
      _formToken(_costController.text),
      _formToken(_costType),
      _formToken(_gateController.text),
      _formToken(_baggageController.text),
      _formToken(_roomController.text),
      _formToken(_ignoreOverlaps ? '1' : '0'),
      _formToken(_breakoutRoomController.text),
      _formToken(_type),
      _formToken(_startZone),
      _formToken(_endZone),
      _clockToken(_start),
      _clockToken(_end),
    ];
    for (final link in _urlLinks) {
      parts.add(_formToken(link.linkName));
      parts.add(_formToken(link.linkUrl));
      parts.add(_formToken(link.linkTitle));
    }
    for (final leg in _extraLegs) {
      parts.addAll([
        _formToken(leg.origin.text),
        _formToken(leg.originCode.text),
        _formToken(leg.destination.text),
        _formToken(leg.destinationCode.text),
        _formToken(leg.flightNumber.text),
        _formToken(leg.duration.text),
        _clockToken(leg.departure),
        _clockToken(leg.arrival),
        _formToken(leg.originZone),
        _formToken(leg.destinationZone),
      ]);
    }
    return parts.join();
  }

  bool _formChanged() => _formSignature() != _openedForm;

  void _acceptOpenedForm() {
    _openedForm = _formSignature();
  }

  Future<void> _onLeaveAttempt() async {
    if (!mounted || _askingToLeave) return;
    if (widget.readOnly || !_formChanged()) {
      _askingToLeave = true;
      await Future<void>.value();
      if (!mounted) return;
      Navigator.pop(context);
      return;
    }
    _askingToLeave = true;
    final choice = await showDialog<_ActivityLeaveChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave this activity?'),
        content: const Text('This activity has unsaved changes.'),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _ActivityLeaveChoice.save),
            child: const Text('Save updates'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _ActivityLeaveChoice.stay),
            child: const Text('Stay on form'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _ActivityLeaveChoice.discard),
            child: const Text('Leave without saving'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == _ActivityLeaveChoice.discard) {
      Navigator.pop(context);
      return;
    }
    if (choice == _ActivityLeaveChoice.save) {
      await _submit();
    }
    if (mounted) _askingToLeave = false;
  }

  void _loadStoredLegs(Activity? activity) {
    if (activity == null || _type != 'flight') return;
    if (activity.legs.isEmpty) {
      _legDurationController.text = _durationTextFor(
        stored: activity.duration?.inMinutes,
        departure: _start,
        arrival: _end,
      );
      return;
    }
    final first = activity.legs.first;
    _originController.text = first.origin;
    _originCodeController.text = first.originCode;
    _destinationController.text = first.destination;
    _destinationCodeController.text = first.destinationCode;
    _flightNumberController.text = first.flightNumber;
    _start = first.departure;
    _end = first.arrival;
    final firstOrigin = first.originTimeZone.trim();
    final firstDestination = first.destinationTimeZone.trim();
    if (firstOrigin.isNotEmpty) _startZone = firstOrigin;
    if (firstDestination.isNotEmpty) _endZone = firstDestination;
    _endZoneCustom = _endZone != _startZone;
    _legDurationController.text = _durationTextFor(
      stored: first.durationMinutes,
      departure: first.departure,
      arrival: first.arrival,
    );
    var previousName = first.destination;
    var previousCode = first.destinationCode;
    for (final leg in activity.legs.skip(1)) {
      final originZone = leg.originTimeZone.trim();
      final destinationZone = leg.destinationTimeZone.trim();
      final durationText = _durationTextFor(
        stored: leg.durationMinutes,
        departure: leg.departure,
        arrival: leg.arrival,
      );
      _extraLegs.add(
        _ExtraLeg(
          origin: leg.origin,
          originCode: leg.originCode,
          destination: leg.destination,
          destinationCode: leg.destinationCode,
          flightNumber: leg.flightNumber,
          duration: durationText,
          departure: leg.departure,
          arrival: leg.arrival,
          originZone: originZone.isNotEmpty ? originZone : _startZone,
          destinationZone: destinationZone.isNotEmpty ? destinationZone : _endZone,
          originFollowsPrevious: chainedDepartureMatches(
            departureName: leg.origin,
            departureCode: leg.originCode,
            arrivalName: previousName,
            arrivalCode: previousCode,
          ),
        ),
      );
      previousName = leg.destination;
      previousCode = leg.destinationCode;
    }
    _syncShownDuration();
    _syncLegAirlines();
  }

  String _durationTextFor({
    required int? stored,
    required DateTime? departure,
    required DateTime? arrival,
  }) {
    if (departure != null && arrival != null && !arrival.isBefore(departure)) {
      return arrival.difference(departure).inMinutes.toString();
    }
    if (stored != null && stored >= 0) return stored.toString();
    return '';
  }

  /// Fills a read-only leg duration from its clocks. A missing clock keeps
  /// the stored minutes instead of clearing them.
  void _writeLegDuration(
    TextEditingController controller,
    DateTime? departure,
    DateTime? arrival,
  ) {
    if (departure == null || arrival == null || arrival.isBefore(departure)) {
      return;
    }
    final next = arrival.difference(departure).inMinutes.toString();
    if (controller.text != next) controller.text = next;
  }

  String _planOrUtc() {
    final planZone = widget.planTimeZone.trim();
    if (planZone.isNotEmpty) return planZone;
    return 'UTC';
  }

  String _openingStartZone(Activity? activity) {
    if (activity != null) {
      final start = activity.startTimeZone.trim();
      if (start.isNotEmpty) return start;
      final origin = activity.originTimeZone?.trim() ?? '';
      if (origin.isNotEmpty) return origin;
      final stored = activity.timeZone.trim();
      if (stored.isNotEmpty) return stored;
    }
    return _planOrUtc();
  }

  String _openingEndZone(Activity? activity, String startZone) {
    if (activity == null) return startZone;
    final end = activity.endTimeZone.trim();
    if (end.isNotEmpty) return end;
    final destination = activity.destinationTimeZone?.trim() ?? '';
    if (destination.isNotEmpty) return destination;
    return startZone;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _durationController.dispose();
    _durationDaysController.dispose();
    _durationHoursController.dispose();
    _durationMinutesPartController.dispose();
    _locationController.dispose();
    _googlePlaceIdController.dispose();
    _detailsController.dispose();
    _bookingReferenceController.dispose();
    _serviceProviderController.dispose();
    _originController.dispose();
    _originCodeController.dispose();
    _destinationController.dispose();
    _destinationCodeController.dispose();
    _flightNumberController.dispose();
    _airlineController.dispose();
    _departGateController.dispose();
    _departBaggageController.dispose();
    _arriveGateController.dispose();
    _arriveBaggageController.dispose();
    _shuttleOriginController.dispose();
    _shuttleOriginCountryController.dispose();
    _shuttleDestinationController.dispose();
    _legDurationController.dispose();
    _costController.dispose();
    _gateController.dispose();
    _baggageController.dispose();
    _roomController.dispose();
    _breakoutRoomController.dispose();
    for (final leg in _extraLegs) {
      leg.dispose();
    }
    for (final leg in _retiredLegs) {
      leg.dispose();
    }
    super.dispose();
  }

  void _onStartZone(String zone) {
    if (zone == _startZone) return;
    setState(() {
      _startZone = zone;
      _startZonePicked = true;
      if (!_endZoneCustom) _endZone = zone;
      _error = null;
    });
  }

  void _onEndZone(String zone) {
    if (zone == _endZone) return;
    setState(() {
      _endZone = zone;
      _endZoneCustom = true;
      _endZonePicked = true;
      _error = null;
    });
  }

  void _pickActivityStartZone(String zone) {
    if (_usesFlightFields) {
      _onStartZone(zone);
      return;
    }
    if (zone == _startZone) return;
    setState(() {
      _startZone = zone;
      _startZonePicked = true;
      _error = null;
    });
  }

  void _pickActivityEndZone(String zone) {
    if (_usesFlightFields && _extraLegs.isNotEmpty) {
      final index = _extraLegs.length - 1;
      if (_extraLegs[index].destinationZone == zone) return;
      _onExtraDestinationZone(index, zone);
      return;
    }
    _onEndZone(zone);
  }

  void _applyPlaceZone(String zone) {
    _placeZone = zone.trim();
    if (_placeZone.isNotEmpty) {
      _applySearchPlaceZone(_placeZone);
      return;
    }
    if (_endZonePicked) return;
    final zones = resolveActivityZones(
      placeZone: _placeZone,
      priorEndZone: widget.priorEndZone,
      planZone: widget.planTimeZone,
      explicitStartZone: _startZonePicked ? _startZone : null,
    );
    _startZone = zones.startZone;
    _endZone = zones.endZone;
  }

  /// A Search places match with an IANA zone sets the clocks for that place.
  /// A location activity uses the place zone for start and end, so re-selecting
  /// the place replaces a zone that was stored earlier. A blank zone keeps
  /// prior end, then the plan zone, unless one was chosen.
  void _applySearchPlaceZone(String zone) {
    final next = zone.trim();
    if (next.isEmpty) {
      _applyPlaceZone('');
      return;
    }
    _placeZone = next;
    if (_usesFlightFields && _extraLegs.isNotEmpty) {
      _extraLegs.last.destinationZone = next;
      _endZonePicked = true;
      return;
    }
    if (!_usesFlightFields && !_usesEndpointPair) {
      _startZone = next;
      _startZonePicked = true;
    }
    _endZone = next;
    _endZoneCustom = _endZone != _startZone;
    _endZonePicked = true;
  }

  /// A flight airport place sets that leg's departure or arrival zone.
  void _applyAirportPlaceZone({
    required int index,
    required bool departing,
    required String zone,
  }) {
    final next = zone.trim();
    if (next.isEmpty) return;
    if (departing) {
      if (index == 0) {
        _startZone = next;
        _startZonePicked = true;
        if (!_endZoneCustom) _endZone = next;
        return;
      }
      _extraLegs[index - 1].originZone = next;
      return;
    }
    if (index == 0 && _extraLegs.isEmpty) {
      _endZone = next;
      _endZoneCustom = _endZone != _startZone;
      _endZonePicked = true;
      return;
    }
    if (index == 0) {
      _endZone = next;
      _endZoneCustom = true;
      _endZonePicked = true;
      return;
    }
    _extraLegs[index - 1].destinationZone = next;
    if (index == _extraLegs.length) {
      _endZone = next;
      _endZonePicked = true;
    }
  }

  void _setStart(DateTime instant) {
    final value = instant.toUtc();
    if (_usesFlightFields) {
      setState(() {
        _start = value;
        _startChanged = true;
        _error = null;
        _writeLegDuration(_legDurationController, value, _end);
        _syncShownDuration(overwrite: true);
      });
      return;
    }
    final next = recalculateActivityTimes(
      current: _timeDraft(),
      edited: ActivityTimeEdit.start,
      start: value,
    );
    setState(() {
      _start = next.start;
      _startChanged = true;
      if (!_sameUtcMinute(next.end, _end)) {
        _end = next.end;
        _endChanged = true;
      }
      _setDurationFields(next.durationMinutes);
      _error = _endBeforeStartError(next.start, next.end);
    });
  }

  void _setEnd(DateTime instant) {
    final value = instant.toUtc();
    if (_usesFlightFields) {
      setState(() {
        _end = value;
        _endChanged = true;
        _error = null;
        _writeLegDuration(_legDurationController, _start, value);
        _syncShownDuration(overwrite: true);
      });
      return;
    }
    final next = recalculateActivityTimes(
      current: _timeDraft(),
      edited: ActivityTimeEdit.end,
      end: value,
    );
    setState(() {
      _end = next.end;
      _endChanged = true;
      if (!_sameUtcMinute(next.start, _start)) {
        _start = next.start;
        _startChanged = true;
      }
      _setDurationFields(next.durationMinutes);
      _error = _endBeforeStartError(next.start, next.end);
    });
  }

  String? _endBeforeStartError(DateTime? start, DateTime? end) {
    if (start != null && end != null && end.isBefore(start)) {
      return 'End must be after start';
    }
    return null;
  }

  void _clearStart() {
    setState(() {
      _start = null;
      _startChanged = true;
      _error = null;
    });
  }

  void _clearEnd() {
    setState(() {
      _end = null;
      _endChanged = true;
      if (!_usesFlightFields) _setDurationFields(null);
      _error = null;
    });
  }

  void _onDurationPartsChanged() {
    final daysText = _durationShowsDays ? _durationDaysController.text.trim() : '';
    final hoursText = _durationHoursController.text.trim();
    final minutesText = _durationMinutesPartController.text.trim();
    final daysInvalid = daysText.isNotEmpty && int.tryParse(daysText) == null;
    final hoursInvalid = hoursText.isNotEmpty && int.tryParse(hoursText) == null;
    final minutesInvalid =
        minutesText.isNotEmpty && int.tryParse(minutesText) == null;
    if (daysInvalid || hoursInvalid || minutesInvalid) {
      _durationController.text = 'bad';
      setState(() => _error = null);
      return;
    }
    if (daysText.isEmpty && hoursText.isEmpty && minutesText.isEmpty) {
      _durationController.clear();
      setState(() => _error = null);
      return;
    }
    final days = daysText.isEmpty ? 0 : int.parse(daysText);
    final hours = hoursText.isEmpty ? 0 : int.parse(hoursText);
    final minutes = minutesText.isEmpty ? 0 : int.parse(minutesText);
    final total = days * 24 * 60 + hours * 60 + minutes;
    if (total < 0) {
      _setDurationFields(0);
      _onDurationChanged('0');
      return;
    }
    final wasDays = _durationShowsDays;
    _durationController.text = '$total';
    final nowDays = total > 24 * 60;
    if (wasDays != nowDays || (nowDays && hours >= 24) || days < 0) {
      _mirrorDurationParts();
    }
    _onDurationChanged('$total');
  }

  void _onDurationChanged(String text) {
    if (_usesFlightFields) {
      setState(() => _error = null);
      return;
    }
    final minutes = int.tryParse(text.trim());
    if (minutes == null || _start == null) {
      setState(() => _error = null);
      return;
    }
    final next = recalculateActivityTimes(
      current: _timeDraft(),
      edited: ActivityTimeEdit.duration,
      durationMinutes: minutes,
    );
    setState(() {
      _end = next.end;
      _endChanged = true;
      _error = null;
    });
  }

  DateTime? get _spanEnd {
    if (_type == 'flight' && _extraLegs.isNotEmpty) {
      return _extraLegs.last.arrival;
    }
    return _end;
  }

  /// Earliest departure and latest arrival from a flight leg or the
  /// Train and Boating origin and destination pair.
  ({DateTime? start, DateTime? end}) _endpointSpan() {
    if (_storedTypeKey(_type) == 'flight') {
      DateTime? earliest;
      DateTime? latest;
      void consider(DateTime? departure, DateTime? arrival) {
        if (departure == null || arrival == null) return;
        if (earliest == null || departure.isBefore(earliest!)) {
          earliest = departure;
        }
        if (latest == null || arrival.isAfter(latest!)) latest = arrival;
      }

      consider(_start, _end);
      for (final leg in _extraLegs) {
        consider(leg.departure, leg.arrival);
      }
      return (start: earliest, end: latest);
    }
    if (_typeUsesEndpointPair(_type) && _start != null && _end != null) {
      return (start: _start, end: _spanEnd ?? _end);
    }
    return (start: null, end: null);
  }

  bool get _endpointSuppliesTimes {
    final span = _endpointSpan();
    return span.start != null && span.end != null;
  }

  bool get _timesLocked =>
      !widget.readOnly &&
      _storedTypeKey(_type) != 'ferry' &&
      _typeKeepsTravelEndpoints(_type) &&
      !_timesOverridden &&
      _endpointSuppliesTimes;

  String _lastDestinationText() {
    if (_extraLegs.isNotEmpty) return _extraLegs.last.destination.text.trim();
    return _destinationController.text.trim();
  }

  String _lastDestinationCode() {
    if (_extraLegs.isNotEmpty) {
      return _extraLegs.last.destinationCode.text.trim();
    }
    return _destinationCodeController.text.trim();
  }

  String _lastDestinationZone() {
    if (_extraLegs.isNotEmpty) return _extraLegs.last.destinationZone;
    return _endZone;
  }

  void _syncShownDuration({bool overwrite = false}) {
    if (!overwrite && _durationController.text.trim().isNotEmpty) return;
    final start = _start;
    final end = _extraLegs.isEmpty ? _end : _extraLegs.last.arrival;
    if (start == null || end == null) return;
    _setDurationFields(end.difference(start).inMinutes);
  }

  bool get _usesFlightFields => _type == 'flight';

  bool get _usesShuttleFields => _type == 'shuttle';

  bool get _usesRoutePlaces => _typeUsesRoutePlaces(_type);

  bool get _usesEndpointPair => _typeUsesEndpointPair(_type);

  bool get _usesRoom =>
      _type == 'lodging' || _type == 'ceremony' || _type == 'reception';

  bool get _usesStayOverlapIgnore => _typeUsesStayOverlapIgnore(_type);

  List<FlightLeg> _collectedLegs() {
    return [
      FlightLeg(
        origin: _originController.text.trim(),
        originCode: _originCodeController.text.trim(),
        originTimeZone: _startZone,
        departure: _start,
        destination: _destinationController.text.trim(),
        destinationCode: _destinationCodeController.text.trim(),
        flightNumber: _flightNumberController.text.trim(),
        destinationTimeZone: _endZone,
        arrival: _end,
        durationMinutes: _wholeMinutes(_legDurationController.text),
      ),
      for (final leg in _extraLegs)
        FlightLeg(
          origin: leg.origin.text.trim(),
          originCode: leg.originCode.text.trim(),
          originTimeZone: leg.originZone,
          departure: leg.departure,
          destination: leg.destination.text.trim(),
          destinationCode: leg.destinationCode.text.trim(),
          flightNumber: leg.flightNumber.text.trim(),
          destinationTimeZone: leg.destinationZone,
          arrival: leg.arrival,
          durationMinutes: _wholeMinutes(leg.duration.text),
        ),
    ];
  }

  void _addLeg() {
    final previous = _lastDestinationText();
    final previousCode = _lastDestinationCode();
    final previousZone = _lastDestinationZone();
    setState(() {
      _extraLegs.add(
        _ExtraLeg(
          origin: previous,
          originCode: previousCode,
          originZone: previousZone,
          destinationZone: previousZone,
          originFollowsPrevious: true,
        ),
      );
      _startChanged = true;
      _endChanged = true;
      _syncFlightLocation();
      _syncShownDuration();
      _syncLegAirlines();
      _error = null;
    });
  }

  void _removeLeg(int index) {
    if (_extraLegs.isEmpty) return;
    setState(() {
      if (index <= 0) {
        final next = _extraLegs.removeAt(0);
        _originController.text = next.origin.text;
        _originCodeController.text = next.originCode.text;
        _destinationController.text = next.destination.text;
        _destinationCodeController.text = next.destinationCode.text;
        _flightNumberController.text = next.flightNumber.text;
        _airlineController.text = next.airline.text;
        _airlineOverridden = next.airlineOverridden;
        _departGateController.text = next.departGate.text;
        _departBaggageController.text = next.departBaggage.text;
        _arriveGateController.text = next.arriveGate.text;
        _arriveBaggageController.text = next.arriveBaggage.text;
        _start = next.departure;
        _end = next.arrival;
        _startZone = next.originZone;
        _endZone = next.destinationZone;
        _endZoneCustom = _endZone != _startZone;
        _legDurationController.text = next.duration.text;
        _writeLegDuration(_legDurationController, _start, _end);
        _retiredLegs.add(next);
      } else {
        _retiredLegs.add(_extraLegs.removeAt(index - 1));
      }
      _startChanged = true;
      _endChanged = true;
      _syncFlightLocation();
      _syncShownDuration();
      _syncLegAirlines();
      _error = null;
    });
  }

  void _setExtraDeparture(int index, DateTime instant) {
    final leg = _extraLegs[index];
    final departure = instant.toUtc();
    setState(() {
      leg.departure = departure;
      _startChanged = true;
      _error = null;
      _writeLegDuration(leg.duration, departure, leg.arrival);
      _syncShownDuration();
    });
  }

  void _setExtraArrival(int index, DateTime instant) {
    final leg = _extraLegs[index];
    final arrival = instant.toUtc();
    setState(() {
      leg.arrival = arrival;
      _endChanged = true;
      _error = null;
      _writeLegDuration(leg.duration, leg.departure, arrival);
      _syncShownDuration(overwrite: true);
    });
  }

  void _onExtraOriginZone(int index, String zone) {
    if (_extraLegs[index].originZone == zone) return;
    setState(() {
      _extraLegs[index].originZone = zone;
      _error = null;
    });
  }

  void _onExtraDestinationZone(int index, String zone) {
    if (_extraLegs[index].destinationZone == zone) return;
    setState(() {
      _extraLegs[index].destinationZone = zone;
      _error = null;
    });
  }

  void _clearExtraDeparture(int index) {
    setState(() {
      _extraLegs[index].departure = null;
      _startChanged = true;
      _error = null;
      _syncShownDuration();
    });
  }

  void _clearExtraArrival(int index) {
    setState(() {
      _extraLegs[index].arrival = null;
      _endChanged = true;
      _error = null;
      _syncShownDuration();
    });
  }

  _ActivityFields? _fields() {
    if (!_typeChosen) {
      setState(() => _error = 'Choose an activity type');
      return null;
    }
    if (_usesFlightFields) _syncFlightLocation();
    final name = _nameController.text.trim();
    final start = _start;
    final end = _spanEnd;
    if (_usesFlightFields) {
      final legDurations = <String>[
        _legDurationController.text,
        for (final leg in _extraLegs) leg.duration.text,
      ];
      for (final text in legDurations) {
        final trimmed = text.trim();
        if (trimmed.isNotEmpty && _wholeMinutes(trimmed) == null) {
          setState(() => _error = 'Enter duration as whole minutes');
          return null;
        }
      }
    }
    final typedDuration = _durationController.text.trim();
    var minutes = _wholeMinutes(typedDuration);
    if (!_timesLocked && typedDuration.isNotEmpty && minutes == null) {
      setState(() => _error = 'Enter duration as whole minutes');
      return null;
    }
    if (_timesLocked) {
      final span = _endpointSpan();
      final lockedStart = span.start;
      final lockedEnd = span.end;
      if (lockedStart != null &&
          lockedEnd != null &&
          !lockedEnd.isBefore(lockedStart)) {
        minutes = lockedEnd.difference(lockedStart).inMinutes;
      }
    }
    final editing = widget.isScreen;
    if (name.isEmpty || (!editing && (start == null || end == null))) {
      setState(() => _error = 'Enter a name, a start, and an end');
      return null;
    }
    if (!_usesFlightFields && start != null && end != null && end.isBefore(start)) {
      setState(() => _error = 'End must be after start');
      return null;
    }
    final costText = _costController.text.trim();
    double? cost;
    if (costText.isNotEmpty) {
      cost = double.tryParse(costText);
      if (cost == null) {
        setState(() => _error = 'Enter cost as a number');
        return null;
      }
      if (cost < 0) {
        setState(() => _error = 'Cost cannot be negative');
        return null;
      }
    }
    if (minutes == null && typedDuration.isEmpty && start != null && end != null) {
      final storedStart = widget.activity?.startTime;
      final storedEnd = widget.activity?.endTime;
      final userSetTimes = !editing || _startChanged || _endChanged;
      if (userSetTimes || (storedStart != null && storedEnd != null)) {
        minutes = end.difference(start).inMinutes;
      }
    }
    var writeDuration = minutes != null;
    if (editing && _endChanged && end == null) {
      minutes = null;
      writeDuration = true;
    }
    var writeStart = !editing || _startChanged;
    var writeEnd = !editing || _endChanged;
    if (_usesFlightFields) {
      writeStart = true;
      writeEnd = true;
      if (_timesLocked) {
        writeDuration = minutes != null;
      } else if (typedDuration.isNotEmpty) {
        minutes = _wholeMinutes(typedDuration);
        writeDuration = true;
      } else if (start != null && end != null && !end.isBefore(start)) {
        minutes = end.difference(start).inMinutes;
        writeDuration = true;
      } else {
        minutes = null;
        writeDuration = true;
      }
    }
    final savedEndZone = _usesFlightFields && _extraLegs.isNotEmpty
        ? _extraLegs.last.destinationZone
        : _endZone;
    return _ActivityFields(
      name: name,
      type: _type,
      start: writeStart ? start : null,
      end: writeEnd ? end : null,
      timeZone: _startZone,
      startTimeZone: _startZone,
      endTimeZone: savedEndZone,
      location: _locationController.text.trim(),
      googlePlaceId: _googlePlaceIdController.text.trim(),
      details: _detailsController.text.trim(),
      bookingReference: _bookingReferenceController.text.trim(),
      cost: cost,
      costType: _costType,
      gate: _usesFlightFields ? _gateController.text.trim() : null,
      baggageClaim: _usesFlightFields ? _baggageController.text.trim() : null,
      roomNumber: _usesRoom ? _roomController.text.trim() : null,
      ignoreOverlaps: _usesStayOverlapIgnore && _ignoreOverlaps,
      origin: _usesRoutePlaces || _usesEndpointPair
          ? _shuttleOriginController.text.trim()
          : null,
      originGooglePlaceId: _typeKeepsEndpointPlaceIds(_type)
          ? _originGooglePlaceId.trim()
          : '',
      originCountry: _usesShuttleFields
          ? _shuttleOriginCountryController.text.trim()
          : null,
      destination: _usesRoutePlaces || _usesEndpointPair
          ? _shuttleDestinationController.text.trim()
          : null,
      destinationGooglePlaceId: _typeKeepsEndpointPlaceIds(_type)
          ? _destinationGooglePlaceId.trim()
          : '',
      originTimeZone: _usesEndpointPair ? _startZone : null,
      destinationTimeZone: _usesEndpointPair ? _endZone : null,
      durationMinutes: minutes,
      writeStart: writeStart,
      writeEnd: writeEnd,
      writeDuration: writeDuration,
      legs: _usesFlightFields ? _collectedLegs() : null,
      roomName: widget.eventPlan ? _breakoutRoomController.text.trim() : null,
      serviceProvider: _serviceProviderController.text.trim(),
      urlLinks: [
        for (final link in _urlLinks)
          if (link.linkUrl.trim().isNotEmpty)
            UrlLink(
              linkName: link.linkName.trim(),
              linkUrl: link.linkUrl.trim(),
              linkTitle: link.linkTitle.trim(),
            ),
      ],
    );
  }

  void _syncFlightLocation() {
    final origin = _originController.text.trim();
    final destination = _lastDestinationText();
    if (origin.isEmpty && destination.isEmpty) return;
    if (origin.isNotEmpty && destination.isNotEmpty) {
      _locationController.text = '$origin to $destination';
      return;
    }
    _locationController.text = origin.isNotEmpty ? origin : destination;
  }

  Future<void> _endSession() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    planProvider.clearPlans();
    await userProvider.logout();
    if (!mounted) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LoginScreen()),
      (route) => false,
    );
  }

  Future<void> _submit() async {
    if (!widget.readOnly) await _fillLinkTitles();
    if (!mounted) return;
    final fields = _fields();
    if (fields == null) return;
    if (!widget.isScreen) {
      Navigator.pop(context, fields);
      return;
    }
    final activityId = widget.activity?.id;
    if (activityId == null || activityId.isEmpty) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final status = await planProvider.updateActivity(
      activityId: activityId,
      name: fields.name,
      type: fields.type,
      startTime: fields.start,
      endTime: fields.end,
      timeZone: fields.timeZone,
      startTimeZone: fields.startTimeZone,
      endTimeZone: fields.endTimeZone,
      location: fields.location,
      googlePlaceId: fields.googlePlaceId,
      details: fields.details,
      bookingReference: fields.bookingReference,
      cost: fields.cost,
      costType: fields.costType,
      gate: fields.gate,
      baggageClaim: fields.baggageClaim,
      roomNumber: fields.roomNumber,
      ignoreOverlaps: fields.ignoreOverlaps,
      origin: fields.origin,
      originGooglePlaceId: fields.originGooglePlaceId,
      originCountry: fields.originCountry,
      destination: fields.destination,
      destinationGooglePlaceId: fields.destinationGooglePlaceId,
      originTimeZone: fields.originTimeZone,
      destinationTimeZone: fields.destinationTimeZone,
      durationMinutes: fields.durationMinutes,
      writeStartTime: fields.writeStart,
      writeEndTime: fields.writeEnd,
      writeDuration: fields.writeDuration,
      legs: fields.legs,
      includeRoomName: fields.roomName != null,
      roomName: fields.roomName ?? '',
      serviceProvider: fields.serviceProvider,
      urlLinks: fields.urlLinks,
      planId: widget.planId ?? widget.activity?.planId ?? '',
      token: userProvider.token,
    );
    if (!mounted) return;
    if (status == 401) {
      await _endSession();
      return;
    }
    if (status == 403) {
      messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
      return;
    }
    if (status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: planProvider.writeMessage ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      return;
    }
    if (status != 200) {
      setState(() => _error = 'Could not update activity');
      return;
    }
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final activity = widget.activity;
    final activityId = activity?.id;
    if (activity == null || activityId == null || activityId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete activity'),
        content: Text('Delete ${activity.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final status = await planProvider.deleteActivity(
      activityId: activityId,
      planId: widget.planId ?? activity.planId,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (status == 401) {
      await _endSession();
      return;
    }
    if (status == 403) {
      messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
      return;
    }
    if (status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: planProvider.writeMessage ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      return;
    }
    if (status != 200) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete activity')),
      );
      return;
    }
    Navigator.pop(context);
  }

  String _placeSearchOpeningText() {
    final typed = placeSearchOpeningQuery(_locationController.text);
    if (typed.isNotEmpty) return typed;
    return (_noticePlaceSearch(widget.activity) ?? '').trim();
  }

  Future<PlaceSearchResult> _searchPlacesFromDialog(
    BuildContext dialogContext,
    String query,
  ) async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final result = await planProvider.searchPlaces(
      query: query,
      token: userProvider.token,
    );
    if (result.status == 401) {
      if (dialogContext.mounted) Navigator.pop(dialogContext);
      if (mounted) await _endSession();
    }
    return result;
  }

  Future<void> _openPlaceSearch() async {
    if (widget.readOnly || _placeSelectBusy) return;
    final opening = _placeSearchOpeningText();
    final picked = await showDialog<PlaceSearchPick>(
      context: context,
      builder: (dialogContext) => PlaceSearchDialog(
        openingQuery: opening,
        onSearch: (query) => _searchPlacesFromDialog(dialogContext, query),
      ),
    );
    if (!mounted || picked == null) return;
    await _selectPlace(picked.place, picked.query);
  }

  void _clearSelectedPlace() {
    if (widget.readOnly) return;
    setState(() {
      _googlePlaceIdController.clear();
      _locationController.clear();
      _selectedPlaceName = '';
      _locationFromPlace = '';
      _error = null;
    });
  }

  Future<void> _openSuggest() async {
    final planId = widget.planId?.trim() ?? '';
    if (planId.isEmpty) return;
    final picked = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _SuggestPlacesSheet(
        planId: planId,
        location: _locationController.text.trim(),
        destination: widget.planDestination.trim(),
        initialType: _type,
      ),
    );
    if (!mounted || picked == null) return;
    if (picked == 'unauthorized') {
      await _endSession();
      return;
    }
    if (picked is! PlaceSuggestion) return;
    final filled = fillActivityFromSuggestion(
      currentName: _nameController.text,
      currentLocation: _locationController.text,
      currentDetails: _detailsController.text,
      placeName: picked.name,
      address: picked.address,
      placeId: picked.placeId,
      summary: picked.summary,
    );
    setState(() {
      _nameController.text = filled.name;
      if (filled.setLocation) _locationController.text = filled.location;
      if (filled.googlePlaceId.isNotEmpty) {
        _googlePlaceIdController.text = filled.googlePlaceId;
        _selectedPlaceName = picked.name.trim();
        if (filled.setLocation) _locationFromPlace = filled.location;
      }
      _detailsController.text = filled.details;
      _applyPlaceZone(placeZoneForAddress(picked.timeZone, picked.address));
    });
  }

  Future<void> _selectPlace(PlaceSuggestion place, String query) async {
    if (_placeSelectBusy) return;
    final idOnly = place.name.trim().isEmpty;
    final selection = applySearchedPlace(place: place, query: query);
    if (selection.googlePlaceId.isEmpty) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _placeSelectBusy = true);
    final charged = await planProvider.selectSearchedPlace(
      googlePlaceId: selection.googlePlaceId,
      query: query,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (charged.status == 401) {
      await _endSession();
      return;
    }
    if (charged.status != 200) {
      setState(() => _placeSelectBusy = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(charged.error ?? 'Could not select this place'),
        ),
      );
      return;
    }
    setState(() {
      _placeSelectBusy = false;
      _googlePlaceIdController.text = selection.googlePlaceId;
      _locationController.text = selection.location;
      _locationFromPlace = selection.location;
      _selectedPlaceName = selection.placeName;
      if (!idOnly) {
        _applySearchPlaceZone(
          placeZoneForAddress(place.timeZone, place.address),
        );
      }
    });
  }

  Future<void> _openEndpointPlaceSearch({required bool origin}) async {
    if (widget.readOnly || _placeSelectBusy) return;
    final controller = origin
        ? _shuttleOriginController
        : _shuttleDestinationController;
    final picked = await showDialog<PlaceSearchPick>(
      context: context,
      builder: (dialogContext) => PlaceSearchDialog(
        openingQuery: placeSearchOpeningQuery(controller.text),
        onSearch: (query) => _searchPlacesFromDialog(dialogContext, query),
      ),
    );
    if (!mounted || picked == null) return;
    await _selectEndpointPlace(
      origin: origin,
      place: picked.place,
      query: picked.query,
    );
  }

  Future<void> _selectEndpointPlace({
    required bool origin,
    required PlaceSuggestion place,
    required String query,
  }) async {
    if (_placeSelectBusy) return;
    final selection = applySearchedPlace(place: place, query: query);
    if (selection.googlePlaceId.isEmpty) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _placeSelectBusy = true);
    final charged = await planProvider.selectSearchedPlace(
      googlePlaceId: selection.googlePlaceId,
      query: query,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (charged.status == 401) {
      await _endSession();
      return;
    }
    if (charged.status != 200) {
      setState(() => _placeSelectBusy = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(charged.error ?? 'Could not select this place'),
        ),
      );
      return;
    }
    final controller = origin
        ? _shuttleOriginController
        : _shuttleDestinationController;
    setState(() {
      _placeSelectBusy = false;
      controller.text = selection.location;
      if (origin) {
        _originGooglePlaceId = selection.googlePlaceId;
        _originMatchedText = selection.location;
      } else {
        _destinationGooglePlaceId = selection.googlePlaceId;
        _destinationMatchedText = selection.location;
      }
      _applyTrainEndpointZone(
        origin: origin,
        zone: placeZoneForAddress(place.timeZone, place.address),
      );
      _error = null;
    });
    _maybeLookupFerryDuration();
  }

  /// A Train Place match with an IANA zone sets that end's zone.
  /// A blank zone leaves the current origin or destination zone.
  void _applyTrainEndpointZone({required bool origin, required String zone}) {
    final next = zone.trim();
    if (next.isEmpty) return;
    if (origin) {
      _startZone = next;
      _startZonePicked = true;
      if (!_endZoneCustom) _endZone = next;
      return;
    }
    _endZone = next;
    _endZoneCustom = true;
    _endZonePicked = true;
  }

  void _clearTrainEndpoint({required bool origin}) {
    if (widget.readOnly) return;
    setState(() {
      if (origin) {
        _shuttleOriginController.clear();
        _originGooglePlaceId = '';
        _originMatchedText = '';
      } else {
        _shuttleDestinationController.clear();
        _destinationGooglePlaceId = '';
        _destinationMatchedText = '';
      }
      _error = null;
    });
  }

  Future<void> _ensureAirports() async {
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final plans = Provider.of<PlanProvider>(context, listen: false);
    await airportCatalog.ensureLoaded(
      token: token,
      fetch: (version) => plans.fetchAirports(token, version: version),
    );
    if (!mounted) return;
    if (_formSignature() != _openedForm) _fillAirportNames();
    setState(() {});
  }

  Future<void> _ensureAirlines() async {
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final plans = Provider.of<PlanProvider>(context, listen: false);
    await airlineCatalog.ensureLoaded(
      token: token,
      fetch: (version) => plans.fetchAirlines(token, version: version),
    );
    if (!mounted) return;
    // Filling an empty Service Provider from the catalog is part of opening.
    final stillClean = !_formChanged();
    _applyAirlineToServiceProvider();
    _syncLegAirlines();
    if (stillClean) _acceptOpenedForm();
    setState(() {});
  }

  void _applyAirlineToServiceProvider([String? flightNumber]) {
    final current = _serviceProviderController.text;
    final numbers = flightNumber == null
        ? <String>[
            _flightNumberController.text,
            for (final leg in _extraLegs) leg.flightNumber.text,
          ]
        : <String>[flightNumber];
    for (final number in numbers) {
      final name = airlineNameForFlight(airlineCatalog.airlines, number);
      final next = serviceProviderForAirline(current: current, airlineName: name);
      if (next.trim().isEmpty || next == current) continue;
      _serviceProviderController.text = next;
      return;
    }
  }

  void _fillAirportNames() {
    void fill(TextEditingController code, TextEditingController name) {
      final match = airportForCompletedCode(airportCatalog.airports, code.text);
      if (match == null) return;
      final current = name.text.trim();
      if (current.isEmpty || current.toUpperCase() == match.code) {
        name.text = match.name;
      }
    }

    fill(_originCodeController, _originController);
    fill(_destinationCodeController, _destinationController);
    for (final leg in _extraLegs) {
      fill(leg.originCode, leg.origin);
      fill(leg.destinationCode, leg.destination);
    }
    _syncFlightLocation();
    for (var index = 0; index < _extraLegs.length; index++) {
      _chainArrival(index);
    }
  }

  void _useAirport(TextEditingController name, Airport airport) {
    name.text = airport.name;
    _syncFlightLocation();
    setState(() => _error = null);
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    required String hint,
    required String tooltip,
    bool number = false,
    bool decimal = false,
    int minLines = 1,
    int maxLines = 1,
    ValueChanged<String>? onChanged,
    bool readOnly = false,
    FocusNode? focusNode,
    Key? fieldKey,
  }) {
    final severalLines = maxLines > 1;
    final locked = readOnly || widget.readOnly;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _textTooltip(
              tooltip,
              TextField(
                key: fieldKey,
                controller: controller,
                focusNode: focusNode,
                enabled: !locked,
                style: const TextStyle(fontSize: 13),
                minLines: minLines,
                maxLines: maxLines,
                keyboardType: decimal
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : number
                    ? TextInputType.number
                    : severalLines
                    ? TextInputType.multiline
                    : null,
                decoration: const InputDecoration(
                  isDense: true,
                  labelStyle: TextStyle(fontSize: 12),
                  floatingLabelStyle: TextStyle(fontSize: 12),
                ).copyWith(labelText: label),
                onChanged: onChanged,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 4),
            child: _FieldHint(hint),
          ),
        ],
      ),
    );
  }

  Widget _removeLegButton(int index) {
    if (_extraLegs.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton(
        onPressed: widget.readOnly ? null : () => _removeLeg(index),
        child: const Text('Remove'),
      ),
    );
  }

  Widget _legArrivalPicker({
    required String id,
    required DateTime? value,
    required String zone,
    required ValueChanged<String> onZoneChanged,
    required ValueChanged<DateTime> onChanged,
    VoidCallback? onClear,
  }) {
    return _UtcDateTimePicker(
      id: id,
      label: 'Arrival',
      timeFormat: widget.timeFormat,
      hint: 'When this leg arrives. The clock uses the time zone beside it.',
      tooltip: 'Arrival time of this leg',
      zoneTooltip: 'Time zone of the destination',
      value: value,
      zone: zone,
      onZoneChanged: onZoneChanged,
      onChanged: onChanged,
      onClear: onClear,
      enabled: !widget.readOnly,
      compact: true,
    );
  }

  int get _legCount => 1 + _extraLegs.length;

  TextEditingController _flightNumberAt(int index) {
    if (index == 0) return _flightNumberController;
    return _extraLegs[index - 1].flightNumber;
  }

  TextEditingController _airlineAt(int index) {
    if (index == 0) return _airlineController;
    return _extraLegs[index - 1].airline;
  }

  bool _airlineIsOverridden(int index) {
    if (index == 0) return _airlineOverridden;
    return _extraLegs[index - 1].airlineOverridden;
  }

  void _markAirlineOverridden(int index) {
    if (index == 0) {
      _airlineOverridden = true;
      return;
    }
    _extraLegs[index - 1].airlineOverridden = true;
  }

  bool _sameDesignator(int index) {
    if (index <= 0) return false;
    final current = flightDesignator(_flightNumberAt(index).text);
    final prior = flightDesignator(_flightNumberAt(index - 1).text);
    return current.isNotEmpty && current == prior;
  }

  bool _airlineLocked(int index) {
    return index > 0 && !_airlineIsOverridden(index) && _sameDesignator(index);
  }

  void _syncLegAirlines() {
    for (var index = 0; index < _legCount; index++) {
      if (_airlineIsOverridden(index)) continue;
      final next = _sameDesignator(index)
          ? _airlineAt(index - 1).text
          : airlineNameForFlight(
              airlineCatalog.airlines,
              _flightNumberAt(index).text,
            );
      final controller = _airlineAt(index);
      if (controller.text != next) controller.text = next;
    }
  }

  void _chainArrival(int index) {
    if (index < 0 || index >= _extraLegs.length) return;
    final next = _extraLegs[index];
    if (!next.originFollowsPrevious) return;
    if (index == 0) {
      next.origin.text = _destinationController.text;
      next.originCode.text = _destinationCodeController.text;
      return;
    }
    final current = _extraLegs[index - 1];
    next.origin.text = current.destination.text;
    next.originCode.text = current.destinationCode.text;
  }

  void _onLegFlightNumber(int index, String value) {
    _applyAirlineToServiceProvider(value);
    _syncLegAirlines();
    setState(() => _error = null);
  }

  void _onLegAirlineEdited(int index) {
    _markAirlineOverridden(index);
    _syncLegAirlines();
    setState(() => _error = null);
  }

  Widget _legPlaceHeading(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _compactLegField({
    required TextEditingController controller,
    required String label,
    required String tooltip,
    required Key fieldKey,
    bool readOnly = false,
    bool italic = false,
    double labelFontSize = 12,
    ValueChanged<String>? onChanged,
  }) {
    final locked = readOnly || widget.readOnly;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: _textTooltip(
        tooltip,
        TextField(
          key: fieldKey,
          controller: controller,
          enabled: !locked,
          style: TextStyle(
            fontSize: 13,
            fontStyle: italic ? FontStyle.italic : null,
          ),
          decoration: InputDecoration(
            isDense: true,
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: TextStyle(fontSize: labelFontSize, letterSpacing: 0),
            floatingLabelStyle: TextStyle(fontSize: labelFontSize, letterSpacing: 0),
          ),
          onChanged: locked ? null : onChanged,
        ),
      ),
    );
  }

  Future<void> _confirmAirportPlace({
    required Airport airport,
    required TextEditingController name,
    required int index,
    required bool departing,
  }) async {
    if (widget.readOnly || _placeSelectBusy) return;
    final picked = await showDialog<PlaceSearchPick>(
      context: context,
      builder: (dialogContext) => PlaceSearchDialog(
        openingQuery: airport.name.trim(),
        onSearch: (query) => _searchPlacesFromDialog(dialogContext, query),
      ),
    );
    if (!mounted || picked == null) return;
    final placeId = picked.place.placeId.trim();
    if (placeId.isEmpty) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _placeSelectBusy = true);
    final saved = await planProvider.saveAirportPlaceId(
      code: airport.code,
      googlePlaceId: placeId,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (saved.status == 401) {
      await _endSession();
      return;
    }
    final stored = saved.airport;
    if (saved.status != 200 || stored == null || stored.googlePlaceId.trim().isEmpty) {
      setState(() => _placeSelectBusy = false);
      messenger.showSnackBar(
        SnackBar(content: Text(saved.error ?? 'Could not save this place')),
      );
      return;
    }
    airportCatalog.rememberPlaceId(stored.code, stored.googlePlaceId);
    if (name.text.trim().isEmpty && airport.name.trim().isNotEmpty) {
      name.text = airport.name;
      if (!departing) _chainArrival(index);
      _syncFlightLocation();
    }
    setState(() {
      _placeSelectBusy = false;
      _applyAirportPlaceZone(
        index: index,
        departing: departing,
        zone: placeZoneForAddress(picked.place.timeZone, picked.place.address),
      );
      _error = null;
    });
  }

  Widget _airportPlaceActions({
    required Airport? airport,
    required String keyPrefix,
    required TextEditingController name,
    required int index,
    required bool departing,
  }) {
    // The slot stays when the button is hidden so both clocks share an x.
    final known = airport;
    if (known == null || widget.readOnly) {
      return const SizedBox(width: 56);
    }
    final linked = known.googlePlaceId.trim().isNotEmpty;
    return SizedBox(
      width: 56,
      child: TextButton(
        key: ValueKey(
          linked ? '$keyPrefix-change-place' : '$keyPrefix-find-place',
        ),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: Size.zero,
          padding: EdgeInsets.zero,
          textStyle: const TextStyle(fontSize: 9, height: 1.05, letterSpacing: 0),
        ),
        onPressed: _placeSelectBusy
            ? null
            : () => _confirmAirportPlace(
                airport: known,
                name: name,
                index: index,
                departing: departing,
              ),
        child: Text(
          linked ? 'Change\nName' : 'Find\nName',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  List<Widget> _endpointRow({
    required int index,
    required bool departing,
    required Widget time,
  }) {
    final extra = index == 0 ? null : _extraLegs[index - 1];
    final name = departing
        ? (extra?.origin ?? _originController)
        : (extra?.destination ?? _destinationController);
    final code = departing
        ? (extra?.originCode ?? _originCodeController)
        : (extra?.destinationCode ?? _destinationCodeController);
    final gate = departing
        ? (extra?.departGate ?? _departGateController)
        : (extra?.arriveGate ?? _arriveGateController);
    final side = departing ? 'depart' : 'arrival';
    final known = airportForCompletedCode(airportCatalog.airports, code.text);
    final linked = (known?.googlePlaceId.trim() ?? '').isNotEmpty;
    return [
      _legPlaceHeading(departing ? 'Departure' : 'Arrival'),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const codeWidth = 94.0;
            const buttonWidth = 56.0;
            const preferredGateWidth = 56.0;
            const gap = 2.0;
            // Font-14 "2/7 10:00 am" (12 glyphs), the 16px clear control,
            // a 2px gap, and a 72px zone box for a font-14 abbreviation.
            const minTimeWidth = 258.0;
            const gaps = gap * 4;
            final maxWidth = constraints.maxWidth;
            // Airport Name takes the pixels that used to sit in the time
            // column after the code, the place button, the short gate, and
            // this larger clock. Both rows share that width. The time field
            // then fills whatever remains on the right.
            var nameWidth = math.max(
              0.0,
              maxWidth -
                  codeWidth -
                  buttonWidth -
                  preferredGateWidth -
                  minTimeWidth -
                  gaps,
            );
            var gateWidth = preferredGateWidth;
            if (nameWidth < 48) {
              // A narrow row cannot hold that clock and a wide name. Keep the
              // name editable and the gate short, and let the clock ellipsize
              // instead of overflowing.
              final afterFixed = math.max(
                0.0,
                maxWidth - codeWidth - buttonWidth - gaps,
              );
              nameWidth = math.min(48.0, afterFixed);
              final afterName = math.max(0.0, afterFixed - nameWidth);
              const clockChrome = 90.0;
              gateWidth = math.min(
                preferredGateWidth,
                math.max(0.0, math.min(28.0, afterName - clockChrome)),
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  width: codeWidth,
                  child: AirportCodeField(
                    controller: code,
                    airports: airportCatalog.airports,
                    label: 'Airport Code',
                    enabled: !widget.readOnly,
                    onText: (_) {
                      if (departing && extra != null) {
                        extra.originFollowsPrevious = false;
                      }
                      if (!departing) _chainArrival(index);
                      setState(() => _error = null);
                    },
                    onAirport: (airport) {
                      if (departing && extra != null) {
                        extra.originFollowsPrevious = false;
                      }
                      _useAirport(name, airport);
                      if (!departing) _chainArrival(index);
                    },
                  ),
                ),
                const SizedBox(width: gap),
                SizedBox(
                  width: nameWidth,
                  child: ClipRect(
                    child: _compactLegField(
                      controller: name,
                      label: 'Airport Name',
                      tooltip: departing
                          ? 'Departing airport name'
                          : 'Arrival airport name',
                      fieldKey: ValueKey('leg-${index + 1}-$side-name'),
                      italic: linked,
                      onChanged: (_) {
                        if (departing && extra != null) {
                          extra.originFollowsPrevious = false;
                        }
                        if (departing && index == 0) _syncFlightLocation();
                        if (!departing) {
                          _chainArrival(index);
                          _syncFlightLocation();
                        }
                        setState(() => _error = null);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: gap),
                _airportPlaceActions(
                  airport: known,
                  keyPrefix: 'leg-${index + 1}-$side',
                  name: name,
                  index: index,
                  departing: departing,
                ),
                const SizedBox(width: gap),
                SizedBox(
                  width: gateWidth,
                  child: _compactLegField(
                    controller: gate,
                    label: 'Gate',
                    labelFontSize: 10,
                    tooltip: 'Optional gate. It is not saved yet.',
                    fieldKey: ValueKey('leg-${index + 1}-$side-gate'),
                  ),
                ),
                const SizedBox(width: gap),
                Expanded(child: time),
              ],
            );
          },
        ),
      ),
    ];
  }

  List<Widget> _legSection(int index) {
    final number = index + 1;
    final extra = index == 0 ? null : _extraLegs[index - 1];
    final duration = extra?.duration ?? _legDurationController;
    final locked = _airlineLocked(index);
    return [
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Leg $number',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ),
            _LegDurationEditor(
              minutes: duration,
              hoursKey: ValueKey('leg-$number-duration-hours'),
              minutesKey: ValueKey('leg-$number-duration-minutes'),
            ),
          ],
        ),
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _textField(
              _flightNumberAt(index),
              'Flight number',
              fieldKey: ValueKey('leg-$number-flight-number'),
              tooltip: 'Flight number for this leg',
              hint: 'Optional, such as DL1234. The airline name comes from the number.',
              onChanged: (value) => _onLegFlightNumber(index, value),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _compactLegField(
              controller: _airlineAt(index),
              label: 'Airline',
              tooltip: 'Airline for this leg',
              fieldKey: ValueKey('leg-$number-airline'),
              readOnly: locked,
              onChanged: (_) => _onLegAirlineEdited(index),
            ),
          ),
          if (locked)
            TextButton(
              key: ValueKey('leg-$number-airline-override'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: const TextStyle(fontSize: 12),
              ),
              onPressed: () {
                _markAirlineOverridden(index);
                setState(() {});
              },
              child: const Text('Override'),
            ),
        ],
      ),
      ..._endpointRow(
        index: index,
        departing: true,
        time: index == 0
            ? _UtcDateTimePicker(
                id: 'leg-1-departure',
                label: 'Departure',
                timeFormat: widget.timeFormat,
                hint: 'When this leg leaves. The clock uses the time zone beside it.',
                tooltip: 'Departure time of this leg',
                zoneTooltip: 'Time zone of the origin',
                value: _start,
                zone: _startZone,
                useStartPanel: true,
                planTimeZone: widget.planTimeZone,
                aboveInstant: widget.aboveInstant,
                fallbackStart: widget.fallbackStart,
                onZoneChanged: _onStartZone,
                onChanged: _setStart,
                onClear: widget.isScreen ? _clearStart : null,
                enabled: !widget.readOnly,
                compact: true,
              )
            : _UtcDateTimePicker(
                id: 'leg-$number-departure',
                label: 'Departure',
                timeFormat: widget.timeFormat,
                hint: 'When this leg leaves. The clock uses the time zone beside it.',
                tooltip: 'Departure time of this leg',
                zoneTooltip: 'Time zone of the origin',
                value: extra!.departure,
                zone: extra.originZone,
                useStartPanel: true,
                planTimeZone: widget.planTimeZone,
                aboveInstant: widget.aboveInstant,
                fallbackStart: widget.fallbackStart,
                onZoneChanged: (zone) => _onExtraOriginZone(index - 1, zone),
                onChanged: (instant) => _setExtraDeparture(index - 1, instant),
                onClear: widget.isScreen
                    ? () => _clearExtraDeparture(index - 1)
                    : null,
                enabled: !widget.readOnly,
                compact: true,
              ),
      ),
      ..._endpointRow(
        index: index,
        departing: false,
        time: index == 0
            ? _legArrivalPicker(
                id: 'leg-1-arrival',
                value: _end,
                zone: _endZone,
                onZoneChanged: _onEndZone,
                onChanged: _setEnd,
                onClear: widget.isScreen ? _clearEnd : null,
              )
            : _legArrivalPicker(
                id: 'leg-$number-arrival',
                value: extra!.arrival,
                zone: extra.destinationZone,
                onZoneChanged: (zone) => _onExtraDestinationZone(index - 1, zone),
                onChanged: (instant) => _setExtraArrival(index - 1, instant),
                onClear: widget.isScreen
                    ? () => _clearExtraArrival(index - 1)
                    : null,
              ),
      ),
      _removeLegButton(index),
    ];
  }

  List<Widget> _flightLegFields() {
    return [
      for (var index = 0; index < _legCount; index++) ..._legSection(index),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: widget.readOnly ? null : _addLeg,
            child: const Text('Add leg'),
          ),
        ),
      ),
    ];
  }

  bool _inputApplies(_ActivityInput input) {
    switch (input) {
      case _ActivityInput.type:
      case _ActivityInput.name:
      case _ActivityInput.start:
      case _ActivityInput.end:
      case _ActivityInput.duration:
      case _ActivityInput.details:
      case _ActivityInput.cost:
      case _ActivityInput.bookingReference:
        return true;
      case _ActivityInput.legs:
      case _ActivityInput.gate:
      case _ActivityInput.baggage:
        return _typeUsesFlightFields(_type);
      case _ActivityInput.room:
        return _typeUsesRoom(_type);
      case _ActivityInput.shuttleOrigin:
      case _ActivityInput.shuttleDestination:
        return _typeUsesRoutePlaces(_type);
      case _ActivityInput.shuttleOriginCountry:
        return _typeUsesShuttleFields(_type);
      case _ActivityInput.location:
        return _typeUsesLocation(_type);
      case _ActivityInput.placeId:
        return _typeUsesPlaceId(_type);
    }
  }

  DateTime _wallDate(DateTime instant, String zone) {
    final named = zone.trim().isEmpty ? 'UTC' : zone.trim();
    final clock = clockInZone(instant.toUtc(), named);
    return DateTime(clock.year, clock.month, clock.day, clock.hour, clock.minute);
  }

  DateTime _pickerSeedInstant() {
    final planZone = widget.planTimeZone.trim().isEmpty
        ? 'UTC'
        : widget.planTimeZone.trim();
    return widget.aboveInstant ??
        widget.fallbackStart ??
        defaultChainStart(existingStarts: const [], planTimeZone: planZone);
  }

  DateTime _visiblePickerWall(bool end) {
    final instant = end ? _spanEnd : _start;
    final zone = end ? _lastDestinationZone() : _startZone;
    return _wallDate(instant ?? _pickerSeedInstant(), zone);
  }

  DateTime _utcFromWall(DateTime wall, String zone) {
    final named = zone.trim().isEmpty ? 'UTC' : zone.trim();
    return instantFromWall(
      year: wall.year,
      month: wall.month,
      day: wall.day,
      hour: wall.hour,
      minute: wall.minute,
      zone: named,
    );
  }

  String _sheetClockLabel(DateTime? instant, String zone) {
    if (instant == null) return 'Choose date and time';
    final clock = clockInZone(instant, zone.trim().isEmpty ? 'UTC' : zone);
    final month = clock.month.toString().padLeft(2, '0');
    final day = clock.day.toString().padLeft(2, '0');
    final date = dateMoreThanTwelveMonthsAhead(
      year: clock.year,
      month: clock.month,
      day: clock.day,
      planTimeZone: widget.planTimeZone,
    )
        ? '$month/$day/${twoDigitYear(clock.year)}'
        : '$month/$day';
    return '$date  ${formatClock(clock.hour, clock.minute, widget.timeFormat)}';
  }

  String _zoneAbbrev(DateTime? instant, String zone) {
    final named = zone.trim().isEmpty ? 'UTC' : zone.trim();
    final abbr = clockInZone(instant ?? DateTime.now().toUtc(), named)
        .abbreviation
        .trim();
    if (abbr.isEmpty) return named;
    return abbr;
  }

  Future<void> _openClockPicker(bool end) async {
    final wall = _visiblePickerWall(end);
    final zone = end ? _lastDestinationZone() : _startZone;
    final named = zone.trim().isEmpty ? 'UTC' : zone.trim();
    final picked = await showCompactDateTimeDialog(
      context: context,
      title: end ? 'End' : 'Start',
      initial: wall,
      subtitle: (value) => zoneDaylightLabel(_utcFromWall(value, named), named),
    );
    if (picked == null || !mounted) return;
    final instant = _utcFromWall(picked, named);
    if (_sameUtcMinute(_utcFromWall(wall, named), instant)) return;
    if (end) {
      _setSheetEnd(instant);
      return;
    }
    _setStart(instant);
  }

  void _setSheetEnd(DateTime instant) {
    if (_usesFlightFields && _extraLegs.isNotEmpty) {
      _setExtraArrival(_extraLegs.length - 1, instant);
      return;
    }
    _setEnd(instant);
  }

  void _clearSheetEnd() {
    if (_usesFlightFields && _extraLegs.isNotEmpty) {
      _clearExtraArrival(_extraLegs.length - 1);
      return;
    }
    _clearEnd();
  }

  void _clearExtraLegs() {
    if (_extraLegs.isEmpty) return;
    _retiredLegs.addAll(_extraLegs);
    _extraLegs.clear();
  }

  /// Flight stores the pair on legs. Train and Boating store one pair.
  void _collapseFlightEndpoints() {
    final destination = _lastDestinationText();
    final destinationCode = _lastDestinationCode();
    final destinationZone = _lastDestinationZone();
    final end = _spanEnd;
    _destinationController.text = destination;
    _destinationCodeController.text = destinationCode;
    _shuttleOriginController.text = _originController.text;
    _shuttleDestinationController.text = destination;
    _endZone = destinationZone;
    _endZoneCustom = _endZone != _startZone;
    if (end != null && !_sameUtcMinute(_end, end)) {
      _end = end;
      _endChanged = true;
    }
    _clearExtraLegs();
  }

  void _applyBoatingCreateTimes() {
    final start = _start ?? _end;
    if (start != null) {
      _start = start;
      _end = start;
    }
    _setDurationFields(0);
    _startChanged = true;
    _endChanged = true;
  }

  /// A new Ferry opens at duration 0. Start stays on the insert chain.
  void _applyFerryCreateTimes() {
    _setDurationFields(0);
    if (_start != null) _end = _start;
    _startChanged = true;
    _endChanged = true;
  }

  /// Previous destination Place ID and its display name, when this origin is empty.
  void _applyFerryOriginFromPrior() {
    if (_originGooglePlaceId.trim().isNotEmpty) return;
    if (_shuttleOriginController.text.trim().isNotEmpty) return;
    final placeId = widget.priorDestinationPlaceId.trim();
    if (placeId.isEmpty) return;
    final name = widget.priorDestinationName.trim();
    _shuttleOriginController.text = name;
    _originGooglePlaceId = placeId;
    _originMatchedText = name;
  }

  String _ferryPairKey() {
    return '${_originGooglePlaceId.trim()}\n${_destinationGooglePlaceId.trim()}';
  }

  bool _ferryPairReady() {
    final origin = _originGooglePlaceId.trim();
    final destination = _destinationGooglePlaceId.trim();
    return origin.isNotEmpty &&
        destination.isNotEmpty &&
        origin != destination;
  }

  String? _formTokenValue() {
    try {
      return Provider.of<UserProvider>(context, listen: false).token;
    } catch (_) {
      return null;
    }
  }

  void _maybeLookupFerryDuration() {
    if (widget.readOnly || _storedTypeKey(_type) != 'ferry') return;
    if (!_ferryPairReady() || _start == null) return;
    final key = _ferryPairKey();
    if (_ferrySettledPairs.contains(key) || _ferryLookupPair == key) return;
    final token = _formTokenValue();
    if (token == null || token.isEmpty) return;
    _ferryLookupPair = key;
    final generation = ++_ferryLookupGeneration;
    _lookupFerryDuration(generation, key, _start!);
  }

  void _applyLookedUpDuration(int minutes) {
    _setDurationFields(minutes);
    if (_start != null) {
      _end = _start!.toUtc().add(Duration(minutes: minutes));
      _endChanged = true;
    }
    _startChanged = true;
  }

  Future<void> _lookupFerryDuration(
    int generation,
    String key,
    DateTime departure,
  ) async {
    final token = _formTokenValue();
    if (token == null || token.isEmpty) return;
    PlanProvider? planProvider;
    try {
      planProvider = Provider.of<PlanProvider>(context, listen: false);
    } catch (_) {
      return;
    }
    final parts = key.split('\n');
    if (parts.length != 2) return;
    final result = await planProvider.ferryTransitDuration(
      originGooglePlaceId: parts[0],
      destinationGooglePlaceId: parts[1],
      departureTime: departure,
      token: token,
    );
    if (!mounted || generation != _ferryLookupGeneration) return;
    if (_ferryPairKey() != key || _storedTypeKey(_type) != 'ferry') return;
    if (result.status == 401) {
      _ferryLookupPair = '';
      await _endSession();
      return;
    }
    if (result.status == 402) {
      _ferryLookupPair = '';
      setState(() => _applyLookedUpDuration(0));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error ?? 'Insufficient AI credits')),
      );
      return;
    }
    _ferrySettledPairs.add(key);
    final minutes = result.status == 200 && !result.noRoute
        ? result.durationMinutes
        : 0;
    setState(() => _applyLookedUpDuration(minutes));
  }

  void _clearEndpointPlaceIds() {
    _originGooglePlaceId = '';
    _destinationGooglePlaceId = '';
    _originMatchedText = '';
    _destinationMatchedText = '';
  }

  void _onEndpointTextEdited({required bool origin}) {
    final id = origin ? _originGooglePlaceId : _destinationGooglePlaceId;
    if (id.isEmpty) {
      setState(() {});
      return;
    }
    final text = (origin
            ? _shuttleOriginController
            : _shuttleDestinationController)
        .text;
    final matched = origin ? _originMatchedText : _destinationMatchedText;
    if (text == matched) {
      setState(() {});
      return;
    }
    setState(() {
      if (origin) {
        _originGooglePlaceId = '';
        _originMatchedText = '';
      } else {
        _destinationGooglePlaceId = '';
        _destinationMatchedText = '';
      }
      _ferryLookupGeneration += 1;
      _ferryLookupPair = '';
    });
  }

  bool _endpointPlaceMatched({required bool origin}) {
    final id = (origin ? _originGooglePlaceId : _destinationGooglePlaceId)
        .trim();
    final matched = origin ? _originMatchedText : _destinationMatchedText;
    final text = (origin
            ? _shuttleOriginController
            : _shuttleDestinationController)
        .text;
    return id.isNotEmpty && matched.isNotEmpty && text == matched;
  }

  void _clearEndpointPair() {
    _shuttleOriginController.clear();
    _shuttleDestinationController.clear();
    _originController.clear();
    _destinationController.clear();
    _originCodeController.clear();
    _destinationCodeController.clear();
    _flightNumberController.clear();
    _airlineController.clear();
    _airlineOverridden = false;
    _departGateController.clear();
    _departBaggageController.clear();
    _arriveGateController.clear();
    _arriveBaggageController.clear();
    _legDurationController.clear();
    _clearExtraLegs();
  }

  void _moveEndpointPair(String from, String to) {
    final fromKeeps = _typeKeepsTravelEndpoints(from);
    final toKeeps = _typeKeepsTravelEndpoints(to);
    if (fromKeeps && toKeeps) {
      if (from == 'flight') {
        _collapseFlightEndpoints();
        return;
      }
      _originController.text = _shuttleOriginController.text;
      _destinationController.text = _shuttleDestinationController.text;
      return;
    }
    if (fromKeeps && !toKeeps) _clearEndpointPair();
  }

  Widget _endpointZoneField({
    required String label,
    required String zone,
    required DateTime? instant,
    required ValueChanged<String> onZone,
    required String id,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: InputDecorator(
        decoration: const InputDecoration(
          isDense: true,
          labelStyle: TextStyle(fontSize: 12),
          floatingLabelStyle: TextStyle(fontSize: 12),
        ).copyWith(labelText: label),
        child: Align(
          alignment: Alignment.centerLeft,
          child: _zoneMenu(
            id: id,
            instant: instant,
            zone: zone,
            onZone: onZone,
          ),
        ),
      ),
    );
  }

  Widget _zoneMenu({
    required String id,
    required DateTime? instant,
    required String zone,
    required ValueChanged<String> onZone,
    bool enabled = true,
    double fontSize = 12,
  }) {
    final named = zone.trim().isEmpty ? 'UTC' : zone.trim();
    final choices = activityZoneOptions(named);
    return Tooltip(
      message: named,
      child: DropdownButton<String>(
        key: ValueKey('$id|$named'),
        value: choices.contains(named) ? named : choices.first,
        isDense: true,
        isExpanded: true,
        underline: const SizedBox.shrink(),
        style: TextStyle(
          fontSize: fontSize,
          color: Theme.of(context).colorScheme.onSurface,
        ),
        items: [
          for (final choice in choices)
            DropdownMenuItem(value: choice, child: Text(choice)),
        ],
        selectedItemBuilder: (context) => [
          for (final choice in choices)
            Text(
              _zoneAbbrev(instant, choice),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: fontSize),
            ),
        ],
        onChanged: !enabled || widget.readOnly
            ? null
            : (next) {
                if (next == null) return;
                onZone(next);
              },
      ),
    );
  }

  Widget _clearCircle(VoidCallback onClear) {
    return IconButton(
      tooltip: 'Clear',
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 18, height: 18),
      style: IconButton.styleFrom(
        shape: const CircleBorder(),
        side: BorderSide(color: Theme.of(context).colorScheme.outline),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onClear,
      icon: const Icon(Icons.close, size: 12),
    );
  }

  Widget _compactClock({
    required String label,
    required DateTime? instant,
    required String zone,
    required VoidCallback onOpen,
    required ValueChanged<String> onZone,
    required String zoneMenuId,
    required bool locked,
    VoidCallback? onClear,
  }) {
    final theme = Theme.of(context);
    final muted = locked || widget.readOnly;
    final color = muted ? theme.disabledColor : theme.colorScheme.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        Row(
          children: [
            Flexible(
              child: InkWell(
                onTap: muted ? null : onOpen,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    _sheetClockLabel(instant, zone),
                    key: ValueKey('$zoneMenuId-clock'),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: color),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: 84,
              child: _zoneMenu(
                id: zoneMenuId,
                instant: instant,
                zone: zone,
                onZone: onZone,
                enabled: !muted,
                fontSize: 14,
              ),
            ),
            if (!muted && onClear != null) ...[
              const SizedBox(width: 2),
              _clearCircle(onClear),
            ],
          ],
        ),
      ],
    );
  }

  Widget _durationPart({
    required Key fieldKey,
    required TextEditingController controller,
    required String suffix,
    required bool frozen,
    required String lockedText,
  }) {
    final gray = frozen || widget.readOnly;
    final style = TextStyle(
      fontSize: 14,
      color: gray
          ? Theme.of(context).disabledColor
          : Theme.of(context).colorScheme.onSurface,
    );
    if (gray) {
      final value = frozen ? lockedText : controller.text.trim();
      final shown = value.isEmpty ? suffix : '$value $suffix';
      return Text(shown, key: fieldKey, style: style);
    }
    // Two font-14 digits plus the suffix. Start and End stay on this row.
    return SizedBox(
      width: suffix == 'min' ? 72 : 48,
      child: TextField(
        key: fieldKey,
        controller: controller,
        enabled: true,
        style: style,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          isDense: true,
          suffixText: suffix,
          suffixStyle: style,
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
        ),
        onChanged: (_) => _onDurationPartsChanged(),
      ),
    );
  }

  String _lockedPart(int minutes, bool hours) {
    final sign = minutes < 0 ? -1 : 1;
    final absMinutes = minutes.abs();
    final value = hours ? absMinutes ~/ 60 : absMinutes % 60;
    return '${sign * value}';
  }

  Widget _scheduleRow() {
    final locked = _timesLocked;
    final span = _endpointSpan();
    final startInstant = locked ? (span.start ?? _start) : _start;
    final endInstant = locked ? (span.end ?? _spanEnd) : _spanEnd;
    final lockedMinutes = span.start != null &&
            span.end != null &&
            !span.end!.isBefore(span.start!)
        ? span.end!.difference(span.start!).inMinutes
        : 0;
    final showOverride =
        _storedTypeKey(_type) != 'ferry' &&
        _typeKeepsTravelEndpoints(_type) &&
        (_endpointSuppliesTimes || _timesOverridden);
    final shownDurationMinutes = locked
        ? lockedMinutes
        : _wholeMinutes(_durationController.text);
    final shownDuration = shownDurationMinutes == null
        ? ''
        : formatActivityDuration(shownDurationMinutes);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _compactClock(
                  label: 'Start',
                  instant: startInstant,
                  zone: _startZone,
                  onOpen: () => _openClockPicker(false),
                  onZone: _pickActivityStartZone,
                  zoneMenuId: 'activity-start-zone',
                  locked: locked,
                  onClear: _start != null ? _clearStart : null,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _compactClock(
                  label: 'End',
                  instant: endInstant,
                  zone: _lastDestinationZone(),
                  onOpen: () => _openClockPicker(true),
                  onZone: _pickActivityEndZone,
                  zoneMenuId: 'activity-end-zone',
                  locked: locked,
                  onClear: endInstant != null ? _clearSheetEnd : null,
                ),
              ),
              const SizedBox(width: 4),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Duration',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: locked || widget.readOnly
                          ? Theme.of(context).disabledColor
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  if (locked || widget.readOnly)
                    Text(
                      shownDuration,
                      key: const ValueKey('duration-display'),
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).disabledColor,
                      ),
                    )
                  else
                    Row(
                      children: [
                        if (_durationShowsDays) ...[
                          _durationPart(
                            fieldKey: const ValueKey('duration-days'),
                            controller: _durationDaysController,
                            suffix: 'D',
                            frozen: false,
                            lockedText: '',
                          ),
                          const SizedBox(width: 4),
                        ],
                        _durationPart(
                          fieldKey: const ValueKey('duration-hours'),
                          controller: _durationHoursController,
                          suffix: 'h',
                          frozen: locked,
                          lockedText: _lockedPart(lockedMinutes, true),
                        ),
                        const SizedBox(width: 4),
                        _durationPart(
                          fieldKey: const ValueKey('duration-minutes'),
                          controller: _durationMinutesPartController,
                          suffix: 'min',
                          frozen: locked,
                          lockedText: _lockedPart(lockedMinutes, false),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
          if (showOverride)
            CheckboxListTile(
              key: const ValueKey('override-activity-times'),
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text(
                'Override start, end, and duration',
                style: TextStyle(fontSize: 12),
              ),
              value: _timesOverridden,
              onChanged: widget.readOnly
                  ? null
                  : (value) => setState(() => _timesOverridden = value ?? false),
            ),
        ],
      ),
    );
  }

  bool get _locationMatchesPlace {
    final placeId = _googlePlaceIdController.text.trim();
    return placeId.isNotEmpty && _locationController.text == _locationFromPlace;
  }

  Widget _locationPlaceButton({required bool linked}) {
    return SizedBox(
      width: 56,
      child: TextButton(
        key: ValueKey(linked ? 'location-change-place' : 'location-find-place'),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: Size.zero,
          padding: EdgeInsets.zero,
          textStyle: const TextStyle(fontSize: 9, height: 1.05, letterSpacing: 0),
        ),
        onPressed: _placeSelectBusy ? null : _openPlaceSearch,
        child: Text(
          linked ? 'Change\nName' : 'Find\nName',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  /// Origin or Destination on a Boating leg. A Search Places match is italic
  /// and stores that side's Place ID. Editing the text clears both.
  Widget _boatingEndpointField({required bool origin}) {
    final controller = origin
        ? _shuttleOriginController
        : _shuttleDestinationController;
    final matched = _endpointPlaceMatched(origin: origin);
    final label = origin ? 'Origin Location' : 'Destination Location';
    final fieldKey = ValueKey(
      origin ? 'boating-origin-location' : 'boating-destination-location',
    );
    final matchKey = ValueKey(
      origin
          ? (matched ? 'boating-origin-matched' : 'boating-origin-unmatched')
          : (matched
              ? 'boating-destination-matched'
              : 'boating-destination-unmatched'),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(key: matchKey, width: 0, height: 0),
          Expanded(
            child: TextField(
              key: fieldKey,
              controller: controller,
              enabled: !widget.readOnly,
              style: TextStyle(
                fontSize: 13,
                fontStyle: matched ? FontStyle.italic : null,
              ),
              decoration: InputDecoration(
                isDense: true,
                labelText: label,
                labelStyle: const TextStyle(fontSize: 12),
                floatingLabelStyle: const TextStyle(fontSize: 12),
              ),
              onChanged: widget.readOnly
                  ? null
                  : (_) => _onEndpointTextEdited(origin: origin),
            ),
          ),
          if (!widget.readOnly) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              key: ValueKey(
                origin ? 'origin-search-places' : 'destination-search-places',
              ),
              onPressed: _placeSelectBusy
                  ? null
                  : () => _openEndpointPlaceSearch(origin: origin),
              child: const Text('Search Places'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _trainPlaceButton({required bool origin, required bool linked}) {
    return SizedBox(
      width: 56,
      child: TextButton(
        key: ValueKey(
          origin
              ? (linked ? 'origin-change-place' : 'origin-find-place')
              : (linked
                  ? 'destination-change-place'
                  : 'destination-find-place'),
        ),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: Size.zero,
          padding: EdgeInsets.zero,
          textStyle: const TextStyle(fontSize: 9, height: 1.05, letterSpacing: 0),
        ),
        onPressed: _placeSelectBusy
            ? null
            : () => _openEndpointPlaceSearch(origin: origin),
        child: Text(
          linked ? 'Change\nName' : 'Find\nName',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  /// Train or Shuttle origin or destination. Find Name / Change Name opens
  /// Place search. Clear removes that end's name and Place ID. Text-only
  /// names stay allowed.
  Widget _trainEndpointField({
    required bool origin,
    String keyPrefix = 'train',
    String? tooltip,
  }) {
    final controller = origin
        ? _shuttleOriginController
        : _shuttleDestinationController;
    final matched = _endpointPlaceMatched(origin: origin);
    final linked =
        (origin ? _originGooglePlaceId : _destinationGooglePlaceId)
            .trim()
            .isNotEmpty;
    final hasValue = linked || controller.text.trim().isNotEmpty;
    final label = origin ? 'Origin' : 'Destination';
    final showControls = !widget.readOnly;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: _textTooltip(
              tooltip ??
                  (origin
                      ? 'Starting place (airport, station, etc.)'
                      : 'Ending place'),
              TextField(
                key: ValueKey(
                  origin
                      ? '$keyPrefix-origin-location'
                      : '$keyPrefix-destination-location',
                ),
                controller: controller,
                enabled: !widget.readOnly,
                style: TextStyle(
                  fontSize: 13,
                  fontStyle: matched ? FontStyle.italic : null,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: label,
                  labelStyle: const TextStyle(fontSize: 12),
                  floatingLabelStyle: const TextStyle(fontSize: 12),
                ),
                onChanged: widget.readOnly
                    ? null
                    : (_) => _onEndpointTextEdited(origin: origin),
              ),
            ),
          ),
          if (showControls) ...[
            const SizedBox(width: 2),
            _trainPlaceButton(origin: origin, linked: linked),
            if (hasValue) ...[
              const SizedBox(width: 4),
              TextButton(
                key: ValueKey(
                  origin ? 'origin-clear-place' : 'destination-clear-place',
                ),
                onPressed: () => _clearTrainEndpoint(origin: origin),
                child: const Text('Clear'),
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// Location stays a fixed width. Find Name / Change Name sits against it,
  /// the same stacked button the flight Airport Name uses.
  Widget _locationField() {
    final linked = _googlePlaceIdController.text.trim().isNotEmpty;
    final showButton = !widget.readOnly;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const buttonWidth = 56.0;
          const gap = 2.0;
          const hintSlot = 28.0;
          const preferredWidth = 320.0;
          final reserve = showButton ? buttonWidth + gap : 0.0;
          final fieldWidth = math.min(
            preferredWidth,
            math.max(0.0, constraints.maxWidth - reserve - hintSlot),
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: fieldWidth,
                child: _textTooltip(
                  'Place name or address',
                  TextField(
                    key: const ValueKey('activity-location'),
                    controller: _locationController,
                    enabled: !widget.readOnly,
                    style: TextStyle(
                      fontSize: 13,
                      fontStyle: _locationMatchesPlace ? FontStyle.italic : null,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Location',
                      labelStyle: TextStyle(fontSize: 12),
                      floatingLabelStyle: TextStyle(fontSize: 12),
                    ),
                    onChanged: widget.readOnly ? null : (_) => setState(() {}),
                  ),
                ),
              ),
              if (showButton) ...[
                const SizedBox(width: gap),
                _locationPlaceButton(linked: linked),
              ],
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: _FieldHint('The place name or address.'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _inputWidget(_ActivityInput input) {
    switch (input) {
      case _ActivityInput.type:
        return const SizedBox.shrink();
      case _ActivityInput.name:
        return _textField(
          _nameController,
          'Name',
          tooltip: 'Short name of this activity',
          hint: 'The name shown on the itinerary.',
        );
      case _ActivityInput.shuttleOrigin:
        if (_usesShuttleFields) {
          return _trainEndpointField(
            origin: true,
            keyPrefix: 'shuttle',
            tooltip: 'Where the shuttle picks up.',
          );
        }
        return _textField(
          _shuttleOriginController,
          'Origin',
          tooltip: 'Starting place (airport, station, etc.)',
          hint: 'Where it leaves from.',
          onChanged: _typeKeepsEndpointPlaceIds(_type)
              ? (_) => _onEndpointTextEdited(origin: true)
              : null,
        );
      case _ActivityInput.shuttleOriginCountry:
        return _textField(
          _shuttleOriginCountryController,
          'Origin country',
          tooltip: 'Country where the shuttle picks up',
          hint: 'The country where the shuttle picks up.',
        );
      case _ActivityInput.shuttleDestination:
        if (_usesShuttleFields) {
          return _trainEndpointField(
            origin: false,
            keyPrefix: 'shuttle',
            tooltip: 'Where the shuttle drops off.',
          );
        }
        return _textField(
          _shuttleDestinationController,
          'Destination',
          tooltip: 'Ending place',
          hint: 'Where it arrives.',
          onChanged: _typeKeepsEndpointPlaceIds(_type)
              ? (_) => _onEndpointTextEdited(origin: false)
              : null,
        );
      case _ActivityInput.start:
        return _scheduleRow();
      case _ActivityInput.end:
      case _ActivityInput.duration:
        return const SizedBox.shrink();
      case _ActivityInput.legs:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _flightLegFields(),
        );
      case _ActivityInput.location:
        return _locationField();
      case _ActivityInput.placeId:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SelectedPlaceLine(
                    placeName: _selectedPlaceName,
                    placeId: _googlePlaceIdController.text,
                    onSearch: widget.readOnly || _placeSelectBusy
                        ? null
                        : _openPlaceSearch,
                    onClear: widget.readOnly ? null : _clearSelectedPlace,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(left: 4, top: 16),
                  child: _FieldHint(
                    'Opens with the location text. The place name is shown. The Place ID is stored for directions.',
                  ),
                ),
              ],
            ),
          ],
        );
      case _ActivityInput.details:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.detailsRichText && !widget.readOnly)
              DetailsListToolbar(controller: _detailsController),
            _textField(
              _detailsController,
              'Details/Notes',
              fieldKey: const ValueKey('activity-details'),
              tooltip: 'Extra notes',
              hint: widget.detailsRichText
                  ? 'Notes about this activity. Use the list buttons for bullets or numbers.'
                  : 'Notes about this activity.',
              minLines: 1,
              maxLines: 4,
            ),
          ],
        );
      case _ActivityInput.bookingReference:
        return _textField(
          _bookingReferenceController,
          'Confirmation / Booking Reference',
          tooltip: 'Confirmation or booking code',
          hint: 'The confirmation or booking reference for this reservation.',
        );
      case _ActivityInput.cost:
        return _textField(
          _costController,
          'Cost',
          tooltip: 'Cost amount',
          hint: 'What this activity costs.',
          decimal: true,
        );
      case _ActivityInput.gate:
        return _textField(
          _gateController,
          'Gate',
          tooltip: 'Departure gate',
          hint: 'The departure gate.',
        );
      case _ActivityInput.baggage:
        return _textField(
          _baggageController,
          'Baggage claim',
          tooltip: 'Where checked bags are collected',
          hint: 'Where checked bags are collected.',
        );
      case _ActivityInput.room:
        return _textField(
          _roomController,
          'Room number',
          tooltip: 'Room for this stay or event',
          hint: 'The room for this stay or event.',
        );
    }
  }

  Widget _ignoreOverlapsControl() {
    return CheckboxListTile(
      key: const ValueKey('ignore-overlaps-stay'),
      value: _ignoreOverlaps,
      onChanged: widget.readOnly
          ? null
          : (value) {
              setState(() => _ignoreOverlaps = value ?? false);
            },
      title: const Text('Ignore overlaps with this stay'),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _costTypeField() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: _textField(
              _costController,
              'Cost',
              tooltip: 'Cost amount',
              hint: 'What this activity costs.',
              decimal: true,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 4,
            child: _fieldTooltip(
              'Estimated is a planned amount. Actual is the amount paid.',
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(value: 'estimated', label: Text('Estimated')),
                  ButtonSegment(value: 'actual', label: Text('Actual')),
                ],
                selected: {_costType},
                onSelectionChanged: widget.readOnly
                    ? null
                    : (next) {
                        setState(() => _costType = next.first);
                      },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _fillLinkTitles() async {
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final plans = Provider.of<PlanProvider>(context, listen: false);
    final next = <UrlLink>[];
    var changed = false;
    for (final link in _urlLinks) {
      final url = link.linkUrl.trim();
      if (url.isEmpty || link.linkTitle.trim().isNotEmpty) {
        next.add(link);
        continue;
      }
      final title = await plans.fetchLinkTitle(url: url, token: token);
      if (!mounted) return;
      if (title.isEmpty) {
        next.add(link);
        continue;
      }
      changed = true;
      next.add(UrlLink(linkName: link.linkName, linkUrl: url, linkTitle: title));
    }
    if (!changed || !mounted) return;
    setState(() => _urlLinks = next);
  }

  Future<String> _lookupLinkTitle(String url) {
    final custom = widget.linkTitleFetcher;
    if (custom != null) return custom(url);
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final plans = Provider.of<PlanProvider>(context, listen: false);
    return plans.fetchLinkTitle(url: url, token: token);
  }

  Future<void> _openAddLink() async {
    if (widget.readOnly) return;
    final added = await showDialog<UrlLink>(
      context: context,
      builder: (context) => _AddLinkDialog(lookupTitle: _lookupLinkTitle),
    );
    if (added == null || !mounted) return;
    setState(() {
      _urlLinks = [..._urlLinks, added];
      _error = null;
    });
  }

  void _removeLink(int index) {
    setState(() {
      _urlLinks = [
        for (var i = 0; i < _urlLinks.length; i++)
          if (i != index) _urlLinks[i],
      ];
    });
  }

  Widget _linkRow(int index) {
    final link = _urlLinks[index];
    final url = link.linkUrl.trim();
    final label = activityLinkLabel(
      linkTitle: link.linkTitle,
      linkName: link.linkName,
      linkUrl: url,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: url.isEmpty ? null : () => _openActivityLink(url),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.primary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
          if (!widget.readOnly)
            IconButton(
              tooltip: 'Remove link',
              visualDensity: VisualDensity.compact,
              onPressed: () => _removeLink(index),
              icon: const Icon(Icons.close, size: 16),
            ),
        ],
      ),
    );
  }

  Widget _linksEditor() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        key: const ValueKey('url-links-group'),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'URL Links',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (var index = 0; index < _urlLinks.length; index++)
                _linkRow(index),
              if (!widget.readOnly)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _openAddLink,
                    child: const Text('Add link'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool get _showPlaceSuggest {
    if ((widget.planId ?? '').trim().isEmpty) return false;
    return activityTypeOffersPlaceSuggest(_type);
  }

  Widget _placeSuggestButton() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: OutlinedButton(
          onPressed: widget.readOnly ? null : _openSuggest,
          child: const Text('Suggest a Place'),
        ),
      ),
    );
  }

  Widget _fieldsColumn() {
    if (!_typeChosen) return const SizedBox.shrink();
    final showLinks =
        _typeUsesLinks(_type) &&
        (!widget.readOnly || _urlLinks.isNotEmpty);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _inputWidget(_ActivityInput.name),
        _inputWidget(_ActivityInput.details),
        if (widget.eventPlan)
          _textField(
            _breakoutRoomController,
            'Room name',
            tooltip: 'Optional ${displayRoomLabel(widget.roomLabel)}',
            hint: 'Optional',
          ),
        _scheduleRow(),
        if (_inputApplies(_ActivityInput.legs)) ..._flightLegFields(),
        if (_inputApplies(_ActivityInput.shuttleOrigin))
          _inputWidget(_ActivityInput.shuttleOrigin),
        if (_inputApplies(_ActivityInput.shuttleOriginCountry))
          _inputWidget(_ActivityInput.shuttleOriginCountry),
        if (_inputApplies(_ActivityInput.shuttleDestination))
          _inputWidget(_ActivityInput.shuttleDestination),
        if (_inputApplies(_ActivityInput.location))
          _inputWidget(_ActivityInput.location),
        if (_usesEndpointPair &&
            (_storedTypeKey(_type) == 'boating' ||
                _storedTypeKey(_type) == 'ferry')) ...[
          _boatingEndpointField(origin: true),
          _endpointZoneField(
            label: 'Origin time zone',
            zone: _startZone,
            instant: _start,
            onZone: _pickActivityStartZone,
            id: 'endpoint-origin-zone',
          ),
          _boatingEndpointField(origin: false),
          _endpointZoneField(
            label: 'Destination time zone',
            zone: _endZone,
            instant: _spanEnd,
            onZone: _pickActivityEndZone,
            id: 'endpoint-destination-zone',
          ),
        ] else if (_usesEndpointPair) ...[
          _trainEndpointField(origin: true),
          _endpointZoneField(
            label: 'Origin time zone',
            zone: _startZone,
            instant: _start,
            onZone: _pickActivityStartZone,
            id: 'endpoint-origin-zone',
          ),
          _trainEndpointField(origin: false),
          _endpointZoneField(
            label: 'Destination time zone',
            zone: _endZone,
            instant: _spanEnd,
            onZone: _pickActivityEndZone,
            id: 'endpoint-destination-zone',
          ),
        ],
        if (_showPlaceSuggest) _placeSuggestButton(),
        _inputWidget(_ActivityInput.bookingReference),
        _costTypeField(),
        if (_inputApplies(_ActivityInput.room)) _inputWidget(_ActivityInput.room),
        if (_usesStayOverlapIgnore) _ignoreOverlapsControl(),
        if (showLinks) _linksEditor(),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
        if (_attachmentActivityId != null) ...[
          const SizedBox(height: 12),
          ActivityAttachmentsSection(
            activityId: _attachmentActivityId!,
            planId: _attachmentPlanId,
          ),
        ] else if (widget.activity == null) ...[
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Save the activity to attach a file.'),
          ),
        ],
      ],
    );
  }

  String? get _attachmentActivityId {
    final id = widget.activity?.id;
    if (id == null || id.trim().isEmpty) return null;
    return id;
  }

  String get _attachmentPlanId {
    final fromWidget = widget.planId?.trim() ?? '';
    if (fromWidget.isNotEmpty) return fromWidget;
    return widget.activity?.planId ?? '';
  }

  Widget _formTitleButton() {
    final text = Text(_formTitle);
    if (widget.readOnly) return text;
    return InkWell(
      key: const ValueKey('activity-type-title'),
      onTap: _openTypeDialog,
      child: text,
    );
  }

  /// The chosen type stays marked while this form is open.
  Widget _selectedTypeBanner() {
    final scheme = Theme.of(context).colorScheme;
    final label = activityTypeLabel(_type);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        key: const ValueKey('activity-type-selected'),
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: widget.readOnly ? null : _openTypeDialog,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  activityTypeIcon(_type),
                  size: 20,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                Icon(Icons.check, size: 18, color: scheme.onPrimaryContainer),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final form = Scaffold(
      appBar: AppBar(
        title: _formTitleButton(),
        actions: [
          if (!widget.readOnly)
            IconButton(
              tooltip: 'Save',
              icon: const Icon(Icons.save),
              onPressed: _typeChosen ? _submit : null,
            ),
          if (!widget.readOnly && widget.activity != null)
            IconButton(
              tooltip: 'Delete activity',
              icon: const Icon(Icons.delete),
              onPressed: _delete,
            ),
          const LogoutAction(),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: activityFormMaxWidth),
          child: _typeChosen
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  children: [
                    _selectedTypeBanner(),
                    _fieldsColumn(),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ),
    );
    // canPop stays false so a keystroke does not have to rebuild.
    // Back checks the opened snapshot. Save and delete call Navigator.pop.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _onLeaveAttempt();
      },
      child: form,
    );
  }
}

class _ActivityTypeDialog extends StatefulWidget {
  final List<String> types;
  final String? current;

  const _ActivityTypeDialog({required this.types, this.current});

  @override
  State<_ActivityTypeDialog> createState() => _ActivityTypeDialogState();
}

class _ActivityTypeDialogState extends State<_ActivityTypeDialog> {
  final FocusNode _focusNode = FocusNode();
  final Map<String, GlobalKey> _rowKeys = {};
  String _prefix = '';
  DateTime? _lastTyped;
  String? _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.current;
    for (final type in widget.types) {
      _rowKeys[type] = GlobalKey();
    }
    HardwareKeyboard.instance.addHandler(_handleKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      _reveal(_selected);
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _focusNode.dispose();
    super.dispose();
  }

  List<String> get _visible {
    final prefix = _prefix.trim().toLowerCase();
    if (prefix.isEmpty) return widget.types;
    return [
      for (final type in widget.types)
        if (activityTypeLabel(type).toLowerCase().startsWith(prefix)) type,
    ];
  }

  bool _typeChoiceSelected(String type) {
    final selected = _selected;
    if (selected == null || selected.trim().isEmpty) return false;
    return _storedTypeKey(type) == _storedTypeKey(selected);
  }

  void _reveal(String? type) {
    final target = type == null ? null : _rowKeys[type]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(target, alignment: 0.3);
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    final character = event.character;
    if (character == null || character.length != 1) return false;
    final lower = character.toLowerCase();
    final code = lower.codeUnitAt(0);
    final letter = code >= 0x61 && code <= 0x7a;
    final digit = code >= 0x30 && code <= 0x39;
    if (!letter && !digit) return false;
    final now = activityTypeDialogClock();
    setState(() {
      _prefix = activityTypeAheadPrefix(
        previous: _prefix,
        lastTyped: _lastTyped,
        now: now,
        character: lower,
      );
      _lastTyped = now;
      final visible = _visible;
      if (visible.isEmpty) {
        _selected = null;
      } else if (_selected == null || !visible.contains(_selected)) {
        _selected = visible.first;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal(_selected);
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final listHeight = (MediaQuery.sizeOf(context).height * 0.45).clamp(
      200.0,
      420.0,
    );
    return AlertDialog(
      title: const Text('Activity type'),
      content: SizedBox(
        width: 320,
        height: listHeight,
        child: Focus(
          focusNode: _focusNode,
          autofocus: true,
          child: visible.isEmpty
              ? const Align(
                  alignment: Alignment.topLeft,
                  child: Text('No matching types'),
                )
              : SingleChildScrollView(
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      children: [
                        for (final type in visible)
                          ListTile(
                            key: _rowKeys[type],
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            selected: _typeChoiceSelected(type),
                            selectedTileColor: Theme.of(
                              context,
                            ).colorScheme.primaryContainer,
                            selectedColor: Theme.of(
                              context,
                            ).colorScheme.onPrimaryContainer,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            leading: Icon(activityTypeIcon(type), size: 20),
                            title: Text(
                              activityTypeLabel(type),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _typeChoiceSelected(type)
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                            trailing: _typeChoiceSelected(type)
                                ? const Icon(Icons.check, size: 18)
                                : null,
                            onTap: () => setState(() => _selected = type),
                          ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('activity-type-cancel'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey('activity-type-ok'),
          onPressed: _selected == null
              ? null
              : () => Navigator.pop(context, _selected),
          child: const Text('OK'),
        ),
      ],
    );
  }
}

class _PrintPlanOptions {
  final bool landscape;
  final bool includeMaps;

  const _PrintPlanOptions({
    required this.landscape,
    required this.includeMaps,
  });
}

class _PrintOrientationDialog extends StatefulWidget {
  const _PrintOrientationDialog();

  @override
  State<_PrintOrientationDialog> createState() =>
      _PrintOrientationDialogState();
}

class _PrintOrientationDialogState extends State<_PrintOrientationDialog> {
  bool _landscape = true;
  bool _includeMaps = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Print'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Portrait')),
              ButtonSegment(value: true, label: Text('Landscape')),
            ],
            selected: {_landscape},
            onSelectionChanged: (next) {
              setState(() => _landscape = next.first);
            },
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _includeMaps,
            onChanged: (next) {
              setState(() => _includeMaps = next ?? false);
            },
            title: const Text('Include maps'),
            subtitle: const Text(
              'A Google Map around each destination that has a Place ID',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(
            context,
            _PrintPlanOptions(
              landscape: _landscape,
              includeMaps: _includeMaps,
            ),
          ),
          child: const Text('Print'),
        ),
      ],
    );
  }
}

class _PlanEditScreen extends StatefulWidget {
  final Plan plan;
  final bool canDelete;

  const _PlanEditScreen({required this.plan, required this.canDelete});

  @override
  State<_PlanEditScreen> createState() => _PlanEditScreenState();
}

class _PlanEditScreenState extends State<_PlanEditScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _destinationController;
  late final TextEditingController _budgetController;
  late final TextEditingController _roomLabelController;
  late final TextEditingController _preVisitController;
  late final TextEditingController _postVisitController;
  late final String _openedPreVisit;
  late final String _openedPostVisit;
  int _profilePreHours = defaultDirectionsPreVisitHours;
  late final Listenable _planText;
  late final String _openedName;
  late final String _openedDestination;
  late final String _openedBudget;
  late final String _openedTimeZone;
  late final bool _openedAutoStart;
  late final bool _openedAutoEnd;
  late final bool _openedDetailsRichText;
  late bool _detailsRichText;
  late final Set<String> _openedHidden;
  late final String _openedGuestChatMode;
  late String _guestChatMode;
  late final String _openedRoomLabel;
  late final String _openedType;
  late String _type;
  late bool _autoStart;
  late bool _autoEnd;
  late final Set<String> _hiddenFields;
  late String _timeZone;
  late String _timeFormat;
  late final String _openedTimeFormat;
  DateTime? _start;
  DateTime? _end;
  DateTime? _openedStart;
  DateTime? _openedEnd;
  String? _error;

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    final place = storedPlanPlace(plan.type, plan.destination, plan.location);
    _type = canonicalPlanType(plan.type);
    _nameController = TextEditingController(text: plan.name);
    _destinationController = TextEditingController(text: place);
    _budgetController = TextEditingController(text: _costBoxText(plan.budget));
    _roomLabelController = TextEditingController(
      text: displayRoomLabel(plan.roomLabel),
    );
    final storedPreVisit = plan.directionsPreVisitHours;
    _preVisitController = TextEditingController(
      text: storedPreVisit == null ? '' : '$storedPreVisit',
    );
    _openedPreVisit = _preVisitController.text.trim();
    final storedPostVisit = plan.directionsPostVisitHours;
    _postVisitController = TextEditingController(
      text: storedPostVisit == null ? '' : '$storedPostVisit',
    );
    _openedPostVisit = _postVisitController.text.trim();
    final viewer = Provider.of<UserProvider>(context, listen: false).currentUser;
    _profilePreHours =
        viewer?.directionsPreVisitHours ?? defaultDirectionsPreVisitHours;
    _loadProfilePreHours(viewer?.id);
    _planText = Listenable.merge([
      _nameController,
      _destinationController,
      _budgetController,
      _roomLabelController,
      _preVisitController,
      _postVisitController,
    ]);
    _start = plan.startDate;
    _end = plan.endDate;
    _openedStart = plan.startDate;
    _openedEnd = plan.endDate;
    final storedZone = plan.timeZone.trim();
    _timeZone = storedZone.isEmpty ? 'UTC' : storedZone;
    _timeFormat = plan.timeFormat == '12' ? '12' : '24';
    _openedTimeFormat = _timeFormat;
    _autoStart = plan.autoCalculateStartDate;
    _autoEnd = plan.autoCalculateEndDate;
    _detailsRichText = plan.detailsRichText;
    _hiddenFields = {
      for (final name in plan.hiddenFields)
        if (guestHiddenFieldNames.contains(name)) name,
    };
    _openedName = plan.name.trim();
    _openedDestination = place;
    _openedType = _type;
    _openedBudget = _budgetController.text.trim();
    _openedTimeZone = _timeZone;
    _openedAutoStart = _autoStart;
    _openedAutoEnd = _autoEnd;
    _openedDetailsRichText = _detailsRichText;
    _openedHidden = Set<String>.from(_hiddenFields);
    _guestChatMode = guestChatModeOf(plan.guestChatMode);
    _openedGuestChatMode = _guestChatMode;
    _openedRoomLabel = _roomLabelController.text.trim();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _destinationController.dispose();
    _budgetController.dispose();
    _roomLabelController.dispose();
    _preVisitController.dispose();
    _postVisitController.dispose();
    super.dispose();
  }

  bool _sameInstant(DateTime? left, DateTime? right) {
    if (left == null || right == null) return left == null && right == null;
    return left.toUtc().microsecondsSinceEpoch ==
        right.toUtc().microsecondsSinceEpoch;
  }

  bool _sameHidden(Set<String> left, Set<String> right) {
    if (left.length != right.length) return false;
    for (final name in left) {
      if (!right.contains(name)) return false;
    }
    return true;
  }

  bool _planChanged() {
    return _nameController.text.trim() != _openedName ||
        _destinationController.text.trim() != _openedDestination ||
        _budgetController.text.trim() != _openedBudget ||
        _timeZone != _openedTimeZone ||
        _timeFormat != _openedTimeFormat ||
        !_sameInstant(_start, _openedStart) ||
        !_sameInstant(_end, _openedEnd) ||
        _autoStart != _openedAutoStart ||
        _autoEnd != _openedAutoEnd ||
        _detailsRichText != _openedDetailsRichText ||
        !_sameHidden(_hiddenFields, _openedHidden) ||
        _guestChatMode != _openedGuestChatMode ||
        _preVisitController.text.trim() != _openedPreVisit ||
        _postVisitController.text.trim() != _openedPostVisit ||
        _type != _openedType ||
        (isEventPlan(_type) &&
            _roomLabelController.text.trim() != _openedRoomLabel);
  }

  Future<void> _loadProfilePreHours(String? userId) async {
    final stored = await AppConfig.storedDirectionsBufferHours(userId);
    if (!mounted || stored == null) return;
    setState(() => _profilePreHours = stored);
  }

  Widget _bufferHoursField({
    required TextEditingController controller,
    required String label,
    required int profileHours,
  }) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final empty = controller.text.trim().isEmpty;
        return TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: label,
            helperText: empty
                ? 'Empty uses your profile default of $profileHours hours'
                : 'Overrides your profile default of $profileHours hours',
          ),
        );
      },
    );
  }

  DateTime get _planZoneAnchor => _start ?? _end ?? DateTime.now().toUtc();

  Widget _planZoneField() {
    final choices = planZoneOptions(_timeZone);
    final anchor = _planZoneAnchor;
    return DropdownButtonFormField<String>(
      key: ValueKey('plan-zone|$_timeZone'),
      initialValue: _timeZone,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Time zone'),
      selectedItemBuilder: (context) => [
        for (final choice in choices)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              zoneDaylightLabel(anchor, choice),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      items: [
        for (final choice in choices)
          DropdownMenuItem(
            value: choice,
            child: Text(planZoneMenuLabel(choice)),
          ),
      ],
      onChanged: (next) {
        if (next == null || next == _timeZone) return;
        setState(() => _timeZone = next);
      },
    );
  }

  Future<void> _endSession() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final navigator = Navigator.of(context);
    planProvider.clearPlans();
    await userProvider.logout();
    if (!mounted) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LoginScreen()),
      (route) => false,
    );
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    final place = _destinationController.text.trim();
    final eventPlan = isEventPlan(_type);
    final timeZone = _timeZone.trim();
    final budgetText = _budgetController.text.trim();
    final double? budget;
    if (budgetText.isEmpty) {
      budget = null;
    } else {
      final parsed = double.tryParse(budgetText);
      if (parsed == null || parsed.isNaN || parsed.isInfinite) {
        setState(() => _error = 'Budget must be a number');
        return;
      }
      budget = parsed;
    }
    final start = _start;
    final end = _end;
    if (name.isEmpty || timeZone.isEmpty) {
      setState(() => _error = 'Enter a name and a time zone');
      return;
    }
    if (place.isEmpty) {
      setState(
        () => _error = eventPlan ? 'Enter a location' : 'Enter a destination',
      );
      return;
    }
    if (start != null && end != null && end.isBefore(start)) {
      setState(() => _error = 'End date must not be before the start date');
      return;
    }
    final preVisitText = _preVisitController.text.trim();
    final postVisitText = _postVisitController.text.trim();
    final int? preVisitHours = preVisitText.isEmpty
        ? null
        : int.tryParse(preVisitText);
    final int? postVisitHours = postVisitText.isEmpty
        ? null
        : int.tryParse(postVisitText);
    if ((preVisitText.isNotEmpty && preVisitHours == null) ||
        (postVisitText.isNotEmpty && postVisitHours == null)) {
      setState(() => _error = 'Enter a whole number of hours');
      return;
    }
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final result = await planProvider.updatePlan(
      planId: widget.plan.id,
      name: name,
      type: canonicalPlanType(_type),
      destination: place,
      location: place,
      budget: budget,
      startDate: start,
      endDate: end,
      timeZone: timeZone,
      timeFormat: _timeFormat,
      autoCalculateStartDate: _autoStart,
      autoCalculateEndDate: _autoEnd,
      detailsRichText: _detailsRichText,
      hiddenFields: [
        for (final name in guestHiddenFieldNames)
          if (_hiddenFields.contains(name)) name,
      ],
      roomLabel: eventPlan ? _roomLabelController.text.trim() : null,
      directionsPreVisitHours: preVisitHours,
      directionsPostVisitHours: postVisitHours,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (result.status == 401) {
      await _endSession();
      return;
    }
    if (result.status == 403) {
      messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.error ?? 'Upgrade to Plus to edit this plan.',
        token: userProvider.token,
      );
      return;
    }
    if (result.status != 200 || result.plan == null) {
      setState(() => _error = result.error ?? 'Could not update plan');
      return;
    }
    if (_guestChatMode != _openedGuestChatMode) {
      final modeResult = await planProvider.updateGuestChatMode(
        planId: widget.plan.id,
        guestChatMode: _guestChatMode,
        token: userProvider.token,
      );
      if (!mounted) return;
      if (modeResult.status == 401) {
        await _endSession();
        return;
      }
      if (modeResult.status == 403) {
        messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
        return;
      }
      if (modeResult.status == 402) {
        await showPlusUpgradeDialog(
          context,
          message: modeResult.error ?? 'Upgrade to Plus to edit this plan.',
          token: userProvider.token,
        );
        return;
      }
      if (modeResult.status != 200 || modeResult.plan == null) {
        setState(
          () => _error = modeResult.error ?? 'Could not update guest chat',
        );
        return;
      }
    }
    _budgetController.text = _costBoxText(result.plan!.budget);
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete plan'),
        content: Text('Delete ${widget.plan.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final planProvider = Provider.of<PlanProvider>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final result = await planProvider.deletePlan(
      planId: widget.plan.id,
      token: userProvider.token,
    );
    if (!mounted) return;
    if (result.status == 401) {
      await _endSession();
      return;
    }
    if (result.status == 403) {
      messenger.showSnackBar(const SnackBar(content: Text('Not allowed')));
      return;
    }
    if (result.status == 402) {
      await showPlusUpgradeDialog(
        context,
        message: result.message ?? 'Upgrade to Plus to delete a plan.',
        token: userProvider.token,
      );
      return;
    }
    if (result.status == 409) {
      final shared = result.sharedWith;
      final detail = shared.isEmpty
          ? 'This plan is still shared with someone else.'
          : 'This plan is still shared with:\n${shared.join('\n')}';
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Plan is still shared'),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    if (result.status != 200) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete plan')),
      );
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit plan'),
        actions: [
          ListenableBuilder(
            listenable: _planText,
            builder: (context, _) {
              if (!_planChanged()) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Save',
                icon: const Icon(Icons.save),
                onPressed: _submit,
              );
            },
          ),
          if (widget.canDelete)
            IconButton(
              tooltip: 'Delete plan',
              icon: const Icon(Icons.delete),
              onPressed: _delete,
            ),
          const LogoutAction(),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListenableBuilder(
            listenable: _nameController,
            builder: (context, _) {
              final typed = _nameController.text.trim();
              return PlanTitleImageHeader(
                planId: widget.plan.id,
                planName: typed.isEmpty ? widget.plan.name : typed,
                token: context.read<UserProvider>().token,
                canEdit: true,
              );
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 12),
          PlanKindFields(
            type: _type,
            place: _destinationController,
            roomLabel: _roomLabelController,
            onChanged: (next) => setState(() => _type = next),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _budgetController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Budget'),
          ),
          const SizedBox(height: 12),
          _planZoneField(),
          _UtcDateTimePicker(
            id: 'plan-start',
            label: 'Start',
            value: _start,
            zone: _timeZone,
            timeFormat: _timeFormat,
            showDaylightLabel: true,
            onChanged: (value) => setState(() => _start = value.toUtc()),
            onClear: () => setState(() => _start = null),
          ),
          _UtcDateTimePicker(
            id: 'plan-end',
            label: 'End',
            value: _end,
            zone: _timeZone,
            timeFormat: _timeFormat,
            showDaylightLabel: true,
            onChanged: (value) => setState(() => _end = value.toUtc()),
            onClear: () => setState(() => _end = null),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-calculate start date'),
            value: _autoStart,
            onChanged: (value) => setState(() => _autoStart = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-calculate end date'),
            value: _autoEnd,
            onChanged: (value) => setState(() => _autoEnd = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Use bullets and numbers in Details'),
            value: _detailsRichText,
            onChanged: (value) => setState(() => _detailsRichText = value),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Time format',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: '12', label: Text('12-hour')),
                ButtonSegment(value: '24', label: Text('24-hour')),
              ],
              selected: {_timeFormat},
              onSelectionChanged: (next) {
                setState(() => _timeFormat = next.first);
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Directions',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _bufferHoursField(
                  controller: _preVisitController,
                  label: 'Hours before',
                  profileHours: _profilePreHours,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _bufferHoursField(
                  controller: _postVisitController,
                  label: 'Hours after',
                  profileHours: context
                          .watch<UserProvider>()
                          .currentUser
                          ?.directionsPostVisitHours ??
                      defaultDirectionsPostVisitHours,
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Guest chat',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: guestChatInteract,
                    label: Text('Full interaction'),
                  ),
                  ButtonSegment(
                    value: guestChatReadOnly,
                    label: Text('Read only'),
                  ),
                  ButtonSegment(
                    value: guestChatNone,
                    label: Text('None'),
                  ),
                ],
                selected: {_guestChatMode},
                onSelectionChanged: (next) {
                  setState(() => _guestChatMode = next.first);
                },
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'Hidden from guests',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          for (final name in guestHiddenFieldNames)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                name == 'destination'
                    ? planPlaceLabel(_type)
                    : (guestHiddenFieldLabels[name] ?? name),
              ),
              value: _hiddenFields.contains(name),
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _hiddenFields.add(name);
                  } else {
                    _hiddenFields.remove(name);
                  }
                });
              },
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
        ],
      ),
    );
  }
}

class _LinkActivitiesDialog extends StatefulWidget {
  final List<Activity> activities;
  final Set<String> checkedIds;
  final String actionLabel;

  const _LinkActivitiesDialog({
    required this.activities,
    required this.checkedIds,
    required this.actionLabel,
  });

  @override
  State<_LinkActivitiesDialog> createState() => _LinkActivitiesDialogState();
}

class _LinkActivitiesDialogState extends State<_LinkActivitiesDialog> {
  late final Set<String> _checked;

  @override
  void initState() {
    super.initState();
    _checked = {
      for (final activity in widget.activities)
        if (widget.checkedIds.contains(activity.id)) activity.id!,
    };
  }

  bool get _allChecked {
    if (widget.activities.isEmpty) return false;
    for (final activity in widget.activities) {
      final id = activity.id;
      if (id == null || id.isEmpty || !_checked.contains(id)) return false;
    }
    return true;
  }

  void _setAll(bool checked) {
    setState(() {
      _checked.clear();
      if (!checked) return;
      for (final activity in widget.activities) {
        final id = activity.id;
        if (id != null && id.isNotEmpty) _checked.add(id);
      }
    });
  }

  void _submit() {
    Navigator.pop(context, [
      for (final activity in widget.activities)
        if (_checked.contains(activity.id)) activity.id!,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Link To This Plan'),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: widget.activities.isEmpty
            ? const Text('No activities yet')
            : Column(
                children: [
                  CheckboxListTile(
                    value: _allChecked,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Select all'),
                    onChanged: (checked) => _setAll(checked == true),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final activity in widget.activities)
                          CheckboxListTile(
                            value: _checked.contains(activity.id),
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              activity.name.trim().isEmpty
                                  ? 'Unnamed activity'
                                  : activity.name.trim(),
                            ),
                            onChanged: (checked) {
                              final id = activity.id;
                              if (id == null || id.isEmpty) return;
                              setState(() {
                                if (checked == true) {
                                  _checked.add(id);
                                } else {
                                  _checked.remove(id);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}
