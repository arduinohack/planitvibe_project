class AirlineListRead {
  final int? status;
  final String version;
  final List<Airline> airlines;

  const AirlineListRead({
    this.status,
    this.version = '',
    this.airlines = const [],
  });
}

class Airline {
  final String iata;
  final String icao;
  final String name;
  final bool active;

  const Airline({
    this.iata = '',
    this.icao = '',
    this.name = '',
    this.active = false,
  });

  factory Airline.fromJson(Map<String, dynamic> json) {
    return Airline(
      iata: json['iata'] == null ? '' : json['iata'].toString().trim(),
      icao: json['icao'] == null ? '' : json['icao'].toString().trim(),
      name: json['name'] == null ? '' : json['name'].toString().trim(),
      active: json['active'] == true,
    );
  }
}
