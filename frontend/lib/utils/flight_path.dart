import '../models/activity.dart';

/// One airport on a flight path. [token] is what the map route receives.
class FlightStop {
  final String token;
  final String label;
  final String key;

  const FlightStop({
    required this.token,
    required this.label,
    required this.key,
  });
}

bool activityIsFlight(Activity activity) {
  final label = activity.typeLabel.trim();
  final stored = label.isNotEmpty ? label : activity.type.name;
  return stored.trim().toLowerCase() == 'flight';
}

bool activityIsBoating(Activity activity) {
  final label = activity.typeLabel.trim();
  final stored = label.isNotEmpty ? label : activity.type.name;
  return stored.trim().toLowerCase() == 'boating';
}

bool activityIsFerry(Activity activity) {
  final label = activity.typeLabel.trim();
  final stored = label.isNotEmpty ? label : activity.type.name;
  return stored.trim().toLowerCase() == 'ferry';
}

List<FlightStop> _endpointPlaceStops(Activity activity) {
  final originId = activity.originGooglePlaceId.trim();
  final destinationId = activity.destinationGooglePlaceId.trim();
  if (originId.isEmpty || destinationId.isEmpty || originId == destinationId) {
    return const [];
  }
  return [
    FlightStop(
      token: 'place:$originId',
      label: (activity.origin ?? '').trim(),
      key: 'place:$originId',
    ),
    FlightStop(
      token: 'place:$destinationId',
      label: (activity.destination ?? '').trim(),
      key: 'place:$destinationId',
    ),
  ];
}

/// Origin then destination when a Boating activity has two different Place IDs.
/// Missing either ID, or the same ID twice, omits the path.
List<FlightStop> boatingPathStops(Activity activity) {
  if (!activityIsBoating(activity)) return const [];
  return _endpointPlaceStops(activity);
}

/// Geodesic path for Boating or Ferry when the two Place IDs differ.
List<FlightStop> placePairPathStops(Activity activity) {
  if (!activityIsBoating(activity) && !activityIsFerry(activity)) return const [];
  return _endpointPlaceStops(activity);
}

FlightStop? _flightStop(String code, String name) {
  final coded = code.trim().toUpperCase();
  if (RegExp(r'^[A-Z]{3}$').hasMatch(coded)) {
    return FlightStop(token: coded, label: coded, key: coded);
  }
  final text = name.trim();
  if (text.isEmpty) return null;
  if (RegExp(r'^[A-Za-z]{3}$').hasMatch(text)) {
    final upper = text.toUpperCase();
    return FlightStop(token: upper, label: upper, key: upper);
  }
  return FlightStop(token: text, label: text, key: text.toLowerCase());
}

List<FlightLeg> _pathLegs(Activity activity) {
  if (activity.legs.isNotEmpty) return activity.legs;
  final origin = activity.origin ?? '';
  final destination = activity.destination ?? '';
  if (origin.trim().isEmpty && destination.trim().isEmpty) return const [];
  return [
    FlightLeg(origin: origin, destination: destination),
  ];
}

/// Origin then destination for each leg. A repeated connection is kept once.
List<FlightStop> flightPathStops(Activity activity) {
  if (!activityIsFlight(activity)) return const [];
  final stops = <FlightStop>[];
  for (final leg in _pathLegs(activity)) {
    final origin = _flightStop(leg.originCode, leg.origin);
    final destination = _flightStop(leg.destinationCode, leg.destination);
    for (final stop in [origin, destination]) {
      if (stop == null) continue;
      if (stops.isNotEmpty && stops.last.key == stop.key) continue;
      stops.add(stop);
    }
  }
  return stops;
}

String flightPathCaption(List<FlightStop> stops) {
  return [
    for (final stop in stops)
      if (stop.label.trim().isNotEmpty) stop.label.trim(),
  ].join(' – ');
}

String flightPathCacheKey(String planId, List<FlightStop> stops) {
  return '${planId.trim()}\n${stops.map((stop) => stop.token).join('\n')}';
}
