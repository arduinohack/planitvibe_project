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
  final String googlePlaceId;

  const Airport({
    required this.code,
    this.name = '',
    this.city = '',
    this.googlePlaceId = '',
  });

  factory Airport.fromJson(Map<String, dynamic> json) {
    return Airport(
      code: json['code'] == null ? '' : json['code'].toString().trim(),
      name: json['name'] == null ? '' : json['name'].toString().trim(),
      city: json['city'] == null ? '' : json['city'].toString().trim(),
      googlePlaceId: json['googlePlaceId'] == null
          ? ''
          : json['googlePlaceId'].toString().trim(),
    );
  }
}

class AirportPlaceWrite {
  final int? status;
  final String? error;
  final Airport? airport;

  const AirportPlaceWrite({this.status, this.error, this.airport});
}
