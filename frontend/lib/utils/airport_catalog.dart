import '../models/airport.dart';

/// In-memory airport list. Refresh after a day, or when the server version changes.
class AirportCatalog {
  AirportCatalog();

  static final AirportCatalog instance = AirportCatalog();

  static const Duration ttl = Duration(hours: 24);

  List<Airport> airports = const [];
  String version = '';
  DateTime? fetchedAt;
  Future<void>? _loading;

  bool get isFresh {
    final at = fetchedAt;
    if (at == null) return false;
    return DateTime.now().difference(at) < ttl;
  }

  Future<void> ensureLoaded({
    required String? token,
    required Future<AirportListRead> Function(String version) fetch,
  }) {
    if (token == null || token.isEmpty || isFresh) return Future<void>.value();
    final pending = _loading;
    if (pending != null) return pending;
    final run = _load(fetch);
    _loading = run;
    return run.whenComplete(() {
      if (identical(_loading, run)) _loading = null;
    });
  }

  Future<void> _load(
    Future<AirportListRead> Function(String version) fetch,
  ) async {
    final result = await fetch(version);
    if (result.status == 304) {
      fetchedAt = DateTime.now();
      return;
    }
    if (result.status != 200) return;
    airports = result.airports;
    version = result.version;
    fetchedAt = DateTime.now();
  }
}

final airportCatalog = AirportCatalog.instance;
