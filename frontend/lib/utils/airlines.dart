import '../models/airline.dart';

/// Empty when the text is not a flight number. `dl 1234` becomes `DL1234`.
String normalizeFlightNumber(String value) {
  final text = value.trim().toUpperCase().replaceAll(RegExp(r'[\s-]+'), '');
  if (text.isEmpty) return '';
  final iata = RegExp(r'^[A-Z0-9]{2}\d{1,4}[A-Z]?$');
  final icao = RegExp(r'^[A-Z]{3}\d{1,4}[A-Z]?$');
  if (iata.hasMatch(text) || icao.hasMatch(text)) return text;
  return '';
}

Airline? _namedAirline(List<Airline> airlines, bool Function(Airline airline) test) {
  Airline? active;
  Airline? any;
  for (final airline in airlines) {
    if (!test(airline)) continue;
    any ??= airline;
    if (airline.active && active == null) active = airline;
  }
  return active ?? any;
}

/// Letters before the flight digits. `DL1234` is `DL`. `UAL456` is `UAL`.
String flightDesignator(String flightNumber) {
  final number = normalizeFlightNumber(flightNumber);
  if (number.isEmpty) return '';
  final icao = RegExp(r'^([A-Z]{3})\d').firstMatch(number);
  if (icao != null) return icao.group(1)!;
  final iata = RegExp(r'^([A-Z0-9]{2})\d').firstMatch(number);
  if (iata != null) return iata.group(1)!;
  return '';
}

/// DL1234 uses the IATA designator. UAL456 uses the ICAO designator.
String airlineNameForFlight(List<Airline> airlines, String flightNumber) {
  final number = normalizeFlightNumber(flightNumber);
  if (number.isEmpty) return '';
  final icao = RegExp(r'^([A-Z]{3})\d').firstMatch(number);
  if (icao != null) {
    final match = _namedAirline(airlines, (airline) => airline.icao == icao.group(1));
    if (match != null && match.name.isNotEmpty) return match.name;
  }
  final iata = RegExp(r'^([A-Z0-9]{2})\d').firstMatch(number);
  if (iata != null) {
    final match = _namedAirline(airlines, (airline) => airline.iata == iata.group(1));
    if (match != null && match.name.isNotEmpty) return match.name;
  }
  return '';
}
