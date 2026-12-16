import '../models/airport.dart';

/// Local matches. Fewer than two characters returns nothing.
List<Airport> filterAirports(List<Airport> airports, String query) {
  final text = query.trim().toLowerCase();
  if (text.length < 2) return const [];
  final codes = <Airport>[];
  final names = <Airport>[];
  for (final airport in airports) {
    if (airport.code.toLowerCase().startsWith(text)) {
      codes.add(airport);
    } else if (airport.name.toLowerCase().contains(text) ||
        airport.city.toLowerCase().contains(text)) {
      names.add(airport);
    }
  }
  final matches = [...codes, ...names];
  if (matches.length > 8) return matches.sublist(0, 8);
  return matches;
}

/// A finished 3-letter code, when that airport is in the cached list.
Airport? airportForCompletedCode(List<Airport> airports, String text) {
  final code = text.trim().toUpperCase();
  if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) return null;
  for (final airport in airports) {
    if (airport.code == code) return airport;
  }
  return null;
}

String airportSuggestionLabel(Airport airport) {
  return '${airport.code} – ${airport.name}';
}

/// Map search for a code that is present in the cached airport list.
Uri? airportPlacesUri(List<Airport> airports, String code) {
  final airport = airportForCompletedCode(airports, code);
  if (airport == null) return null;
  final name = airport.name.trim();
  final query = name.isEmpty ? airport.code : '$name ${airport.code}';
  return Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': query,
  });
}

/// Places link for an airport that already has a Google Place ID.
Uri? airportPlaceLinkUri(Airport airport) {
  final id = airport.googlePlaceId.trim();
  if (id.isEmpty) return null;
  final name = airport.name.trim();
  final query = name.isEmpty ? airport.code : '$name ${airport.code}';
  return Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': query,
    'query_place_id': id,
  });
}

/// The next departure still matches this arrival, so it can keep following it.
bool chainedDepartureMatches({
  required String departureName,
  required String departureCode,
  required String arrivalName,
  required String arrivalCode,
}) {
  final originName = departureName.trim();
  final arrival = arrivalName.trim();
  final originCode = departureCode.trim().toUpperCase();
  final destinationCode = arrivalCode.trim().toUpperCase();
  if (originName.isEmpty && originCode.isEmpty) return false;
  if (originCode.isEmpty && destinationCode.isEmpty) {
    return originName.isNotEmpty && originName == arrival;
  }
  if (originCode.isEmpty || originCode != destinationCode) return false;
  if (originName.isEmpty || arrival.isEmpty) return true;
  return originName == arrival;
}

String codedPlaceLabel(String code, String name) {
  final stored = code.trim().toUpperCase();
  final place = name.trim();
  if (stored.isEmpty) return place;
  if (place.isEmpty || place.toUpperCase() == stored) return stored;
  return '$stored – $place';
}
