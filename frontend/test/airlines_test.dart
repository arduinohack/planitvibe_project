import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/airline.dart';
import 'package:planitvibe_frontend/utils/airlines.dart';

void main() {
  const airlines = [
    Airline(iata: 'DL', icao: 'DAL', name: 'Delta Air Lines', active: true),
    Airline(iata: 'UA', icao: 'UAL', name: 'United Airlines', active: true),
    Airline(iata: 'DL', icao: 'OLD', name: 'Old Delta', active: false),
  ];

  test('a flight number shows the airline and an unknown code does not', () {
    expect(airlineNameForFlight(airlines, 'dl 1234'), 'Delta Air Lines');
    expect(airlineNameForFlight(airlines, 'UAL456'), 'United Airlines');
    expect(airlineNameForFlight(airlines, 'ZZ999'), '');
    expect(normalizeFlightNumber('DL1234'), 'DL1234');
    expect(normalizeFlightNumber('nope'), '');
    expect(flightDesignator('dl 1234'), 'DL');
    expect(flightDesignator('UAL456'), 'UAL');
    expect(flightDesignator('nope'), '');
    expect(flightDesignator('DL100'), flightDesignator('DL200'));
    expect(flightDesignator('AA100') == flightDesignator('AAL100'), isFalse);
  });
}
