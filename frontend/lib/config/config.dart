import 'package:shared_preferences/shared_preferences.dart';

class AppConfig {
  static const String _timeoutKey = 'network_timeout_seconds';
  static const String _durationKey = 'default_duration_minutes';
  static const String _directionsBufferKey = 'directions_buffer_hours';
  static const int _defaultTimeoutSeconds = 30;
  static const int _defaultDurationMinutes = 60;
  static const int defaultDirectionsBufferHours = 2;

  static String _bufferKey(String? userId) {
    final id = userId?.trim() ?? '';
    if (id.isEmpty) return _directionsBufferKey;
    return '$_directionsBufferKey:$id';
  }

  /// Hours before an activity when directions switch to the current location.
  /// Missing or negative stored values use 2.
  static Future<int> directionsBufferHours(String? userId) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getInt(_bufferKey(userId));
    if (stored == null || stored < 0) return defaultDirectionsBufferHours;
    return stored;
  }

  static Future<void> setDirectionsBufferHours(
    String? userId,
    int hours,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_bufferKey(userId), hours < 0 ? 0 : hours);
  }

  // Get timeout seconds from SharedPreferences (default 30s)
  static Future<int> get timeoutSeconds async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_timeoutKey) ?? _defaultTimeoutSeconds;
  }

  // Set timeout seconds
  static Future<void> setTimeoutSeconds(int seconds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_timeoutKey, seconds);
  }

  // Get default duration in minutes (default 60min)
  static Future<int> get defaultDurationMinutes async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_durationKey) ?? _defaultDurationMinutes;
  }

  // Set default duration in minutes
  static Future<void> setDefaultDurationMinutes(int minutes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_durationKey, minutes);
  }
}
