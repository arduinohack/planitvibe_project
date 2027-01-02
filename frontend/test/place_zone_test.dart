import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/utils/activity_time.dart';
import 'package:planitvibe_frontend/utils/place_zone.dart';

void main() {
  test('Queensland places store a year-round zone', () {
    expect(
      placeZoneForAddress('Australia/Brisbane', 'Cairns QLD, Australia'),
      'Australia/Brisbane',
    );
    expect(
      placeZoneForAddress(
        'Australia/Sydney',
        'Airport Ave, Cairns City QLD 4870, Australia',
      ),
      'Australia/Brisbane',
    );
    expect(
      placeZoneForAddress('', 'Townsville QLD, Australia'),
      'Australia/Brisbane',
    );
    expect(
      placeZoneForAddress(
        'Australia/Lindeman',
        'Lindeman Island QLD, Australia',
      ),
      'Australia/Lindeman',
    );
  });

  test('NSW, Victoria, and non-Australian places keep their zones', () {
    expect(
      placeZoneForAddress('Australia/Sydney', 'Mascot NSW 2020, Australia'),
      'Australia/Sydney',
    );
    expect(
      placeZoneForAddress(
        'Australia/Melbourne',
        'Melbourne Airport VIC 3045, Australia',
      ),
      'Australia/Melbourne',
    );
    expect(
      placeZoneForAddress('Europe/Paris', 'Paris, France'),
      'Europe/Paris',
    );
    expect(placeZoneForAddress('', 'Paris, France'), '');
  });

  test('Brisbane shows AEST in January and July', () {
    final january = DateTime.parse('2027-01-15T02:00:00Z');
    final july = DateTime.parse('2027-07-15T02:00:00Z');
    expect(clockInZone(january, 'Australia/Brisbane').abbreviation, 'AEST');
    expect(clockInZone(july, 'Australia/Brisbane').abbreviation, 'AEST');
    expect(clockInZone(january, 'Australia/Sydney').abbreviation, 'AEDT');
    expect(clockInZone(july, 'Australia/Sydney').abbreviation, 'AEST');
    expect(clockInZone(january, 'Australia/Melbourne').abbreviation, 'AEDT');
  });
}
