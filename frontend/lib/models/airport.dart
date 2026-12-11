class AirportListRead {
  final int? status;
  final String version;
  final List<Airport> airports;

  const AirportListRead({
    this.status,
    this.version = '',
    this.airports = const [],
  });
}

class Airport {
  final String code;
  final String name;
  final String city;

  const Airport({
    required this.code,
    this.name = '',
    this.city = '',
  });

  factory Airport.fromJson(Map<String, dynamic> json) {
    return Airport(
      code: json['code'] == null ? '' : json['code'].toString().trim(),
      name: json['name'] == null ? '' : json['name'].toString().trim(),
      city: json['city'] == null ? '' : json['city'].toString().trim(),
    );
  }
}
