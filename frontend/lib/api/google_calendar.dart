import 'dart:convert';

import 'api_client.dart' as api;
import '../config/constants.dart';

class GoogleCalendarStatus {
  final int status;
  final bool connected;
  final String? error;

  const GoogleCalendarStatus({
    required this.status,
    required this.connected,
    this.error,
  });
}

class GoogleCalendarConnectResult {
  final int status;
  final String? url;
  final String? error;

  const GoogleCalendarConnectResult({
    required this.status,
    this.url,
    this.error,
  });
}

class FreeBusyPerson {
  final String userId;
  final String name;
  final List<FreeBusyBlock> blocks;

  const FreeBusyPerson({
    required this.userId,
    required this.name,
    this.blocks = const [],
  });
}

class FreeBusyBlock {
  final String start;
  final String end;

  const FreeBusyBlock({required this.start, required this.end});
}

class FreeBusySlot {
  final String date;
  final String? start;
  final String? end;
  final List<FreeBusyPerson> free;
  final List<FreeBusyPerson> busy;
  final List<FreeBusyPerson> notConnected;

  const FreeBusySlot({
    required this.date,
    this.start,
    this.end,
    required this.free,
    required this.busy,
    required this.notConnected,
  });
}

class FreeBusyResult {
  final int status;
  final String? error;
  final String timeZone;
  final String startDate;
  final String endDate;
  final String windowStart;
  final String windowEnd;
  final String granularity;
  final List<FreeBusySlot> days;
  final List<FreeBusySlot> hours;

  const FreeBusyResult({
    required this.status,
    this.error,
    this.timeZone = 'UTC',
    this.startDate = '',
    this.endDate = '',
    this.windowStart = '00:00',
    this.windowEnd = '24:00',
    this.granularity = 'day',
    this.days = const [],
    this.hours = const [],
  });
}

String? _apiMessage(String body) {
  try {
    final data = json.decode(body);
    if (data is! Map) return null;
    final message = data['message'] ?? data['msg'];
    if (message is! String) return null;
    final text = message.trim();
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

Map<String, String>? _authHeaders(String? token) {
  if (token == null || token.isEmpty) return null;
  return {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };
}

String _text(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

List<FreeBusyPerson> _people(dynamic value, {bool withBlocks = false}) {
  if (value is! List) return const [];
  final people = <FreeBusyPerson>[];
  for (final row in value) {
    if (row is! Map) continue;
    final map = Map<String, dynamic>.from(row);
    final blocks = <FreeBusyBlock>[];
    if (withBlocks && map['blocks'] is List) {
      for (final block in map['blocks'] as List) {
        if (block is! Map) continue;
        final start = _text(block['start']);
        final end = _text(block['end']);
        if (start.isEmpty || end.isEmpty) continue;
        blocks.add(FreeBusyBlock(start: start, end: end));
      }
    }
    people.add(
      FreeBusyPerson(
        userId: _text(map['userId']),
        name: _text(map['name']),
        blocks: blocks,
      ),
    );
  }
  return people;
}

FreeBusySlot _slot(Map<String, dynamic> map) {
  return FreeBusySlot(
    date: _text(map['date']),
    start: _text(map['start']).isEmpty ? null : _text(map['start']),
    end: _text(map['end']).isEmpty ? null : _text(map['end']),
    free: _people(map['free']),
    busy: _people(map['busy'], withBlocks: true),
    notConnected: _people(map['notConnected']),
  );
}

Future<GoogleCalendarStatus> fetchGoogleCalendarStatus(String? token) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const GoogleCalendarStatus(status: 401, connected: false);
  }
  try {
    final response = await api.get(
      Uri.parse('$backendBaseUrl$apiUserGoogleCalendar'),
      headers: headers,
    );
    if (response.statusCode != 200) {
      return GoogleCalendarStatus(
        status: response.statusCode,
        connected: false,
        error: _apiMessage(response.body),
      );
    }
    final data = json.decode(response.body);
    final connected = data is Map && data['connected'] == true;
    return GoogleCalendarStatus(status: 200, connected: connected);
  } catch (_) {
    return const GoogleCalendarStatus(
      status: 0,
      connected: false,
      error: 'Could not load Google Calendar status',
    );
  }
}

Future<GoogleCalendarConnectResult> startGoogleCalendarConnect(
  String? token,
) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const GoogleCalendarConnectResult(status: 401);
  }
  try {
    final response = await api.post(
      Uri.parse('$backendBaseUrl$apiUserGoogleCalendarConnect'),
      headers: headers,
    );
    if (response.statusCode != 200) {
      return GoogleCalendarConnectResult(
        status: response.statusCode,
        error: _apiMessage(response.body) ?? 'Could not start Google Calendar',
      );
    }
    final data = json.decode(response.body);
    final url = data is Map ? _text(data['url']) : '';
    if (url.isEmpty) {
      return const GoogleCalendarConnectResult(
        status: 500,
        error: 'Could not start Google Calendar',
      );
    }
    return GoogleCalendarConnectResult(status: 200, url: url);
  } catch (_) {
    return const GoogleCalendarConnectResult(
      status: 0,
      error: 'Could not start Google Calendar',
    );
  }
}

Future<GoogleCalendarStatus> disconnectGoogleCalendar(String? token) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const GoogleCalendarStatus(status: 401, connected: false);
  }
  try {
    final response = await api.delete(
      Uri.parse('$backendBaseUrl$apiUserGoogleCalendar'),
      headers: headers,
    );
    if (response.statusCode != 200) {
      return GoogleCalendarStatus(
        status: response.statusCode,
        connected: true,
        error: _apiMessage(response.body) ?? 'Could not disconnect Google Calendar',
      );
    }
    return const GoogleCalendarStatus(status: 200, connected: false);
  } catch (_) {
    return const GoogleCalendarStatus(
      status: 0,
      connected: true,
      error: 'Could not disconnect Google Calendar',
    );
  }
}

Future<FreeBusyResult> queryPlanFreeBusy({
  required String? token,
  required String planId,
  required String startDate,
  required String endDate,
  String? windowStart,
  String? windowEnd,
  String granularity = 'day',
}) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const FreeBusyResult(status: 401, error: 'Sign in required');
  }
  final body = <String, dynamic>{
    'startDate': startDate,
    'endDate': endDate,
    'granularity': granularity,
  };
  if (windowStart != null &&
      windowStart.isNotEmpty &&
      windowEnd != null &&
      windowEnd.isNotEmpty) {
    body['windowStart'] = windowStart;
    body['windowEnd'] = windowEnd;
  }
  final path = apiPlanFreeBusy.replaceAll('{planId}', planId);
  try {
    final response = await api.post(
      Uri.parse('$backendBaseUrl$path'),
      headers: headers,
      body: json.encode(body),
    );
    if (response.statusCode != 200) {
      return FreeBusyResult(
        status: response.statusCode,
        error: _apiMessage(response.body) ?? 'Could not load free/busy',
      );
    }
    final data = json.decode(response.body);
    if (data is! Map) {
      return const FreeBusyResult(status: 500, error: 'Could not load free/busy');
    }
    final map = Map<String, dynamic>.from(data);
    final days = <FreeBusySlot>[];
    if (map['days'] is List) {
      for (final row in map['days'] as List) {
        if (row is Map) days.add(_slot(Map<String, dynamic>.from(row)));
      }
    }
    final hours = <FreeBusySlot>[];
    if (map['hours'] is List) {
      for (final row in map['hours'] as List) {
        if (row is Map) hours.add(_slot(Map<String, dynamic>.from(row)));
      }
    }
    return FreeBusyResult(
      status: 200,
      timeZone: _text(map['timeZone']).isEmpty ? 'UTC' : _text(map['timeZone']),
      startDate: _text(map['startDate']),
      endDate: _text(map['endDate']),
      windowStart: _text(map['windowStart']).isEmpty
          ? '00:00'
          : _text(map['windowStart']),
      windowEnd:
          _text(map['windowEnd']).isEmpty ? '24:00' : _text(map['windowEnd']),
      granularity:
          _text(map['granularity']).isEmpty ? 'day' : _text(map['granularity']),
      days: days,
      hours: hours,
    );
  } catch (_) {
    return const FreeBusyResult(status: 0, error: 'Could not load free/busy');
  }
}
