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

String codedPlaceLabel(String code, String name) {
  final stored = code.trim().toUpperCase();
  final place = name.trim();
  if (stored.isEmpty) return place;
  if (place.isEmpty || place.toUpperCase() == stored) return stored;
  return '$stored – $place';
}
