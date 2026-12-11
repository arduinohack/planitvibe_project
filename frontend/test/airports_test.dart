import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/airport.dart';
import 'package:planitvibe_frontend/utils/airports.dart';

void main() {
  const airports = [
    Airport(
      code: 'ATL',
      name: 'Hartsfield-Jackson Atlanta',
      city: 'Atlanta',
    ),
    Airport(code: 'AUS', name: 'Austin-Bergstrom', city: 'Austin'),
    Airport(code: 'LAX', name: 'Los Angeles', city: 'Los Angeles'),
  ];

  test('two characters filter the cached list and three fill the name', () {
    expect(filterAirports(airports, 'A'), isEmpty);
    expect(filterAirports(airports, 'at').map((airport) => airport.code), [
      'ATL',
    ]);
    expect(
      airportSuggestionLabel(airports.first),
      'ATL – Hartsfield-Jackson Atlanta',
    );
    final filled = airportForCompletedCode(airports, 'atl');
    expect(filled?.code, 'ATL');
    expect(filled?.name, 'Hartsfield-Jackson Atlanta');
    expect(airportForCompletedCode(airports, 'AT'), isNull);
    expect(airportForCompletedCode(airports, 'ZZZ'), isNull);
    expect(
      codedPlaceLabel('ATL', 'Hartsfield-Jackson Atlanta'),
      'ATL – Hartsfield-Jackson Atlanta',
    );
    expect(codedPlaceLabel('', 'Atlanta'), 'Atlanta');
  });
}
