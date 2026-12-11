import '../models/airline.dart';

/// In-memory airline list. Refresh after a day, or when the server version changes.
class AirlineCatalog {
  AirlineCatalog();

  static final AirlineCatalog instance = AirlineCatalog();

  static const Duration ttl = Duration(hours: 24);

  List<Airline> airlines = const [];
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
    required Future<AirlineListRead> Function(String version) fetch,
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
    Future<AirlineListRead> Function(String version) fetch,
  ) async {
    final result = await fetch(version);
    if (result.status == 304) {
      fetchedAt = DateTime.now();
      return;
    }
    if (result.status != 200) return;
    airlines = result.airlines;
    version = result.version;
    fetchedAt = DateTime.now();
  }
}

final airlineCatalog = AirlineCatalog.instance;
