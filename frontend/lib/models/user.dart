import '../utils/boat_navigation.dart';
import '../utils/directions_window.dart';

enum UserRole { vibeCoordinator, vibePlanner, wanderer }

String _text(dynamic value) {
  if (value == null) return '';
  return value.toString();
}

Map<String, dynamic> _objectMap(dynamic value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

bool _boolOr(dynamic value, bool fallback) {
  if (value is bool) return value;
  return fallback;
}

String _temperatureUnit(dynamic value) {
  return _text(value).trim().toLowerCase() == 'c' ? 'c' : 'f';
}

/// Missing or unknown stays 12-hour, the user default.
String _timeFormat(dynamic value) {
  return _text(value).trim() == '24' ? '24' : '12';
}

class Address {
  final String street;
  final String city;
  final String state;
  final String country;
  final String postalCode;

  Address({
    required this.street,
    required this.city,
    required this.state,
    required this.country,
    required this.postalCode,
  });

  // From JSON
  factory Address.fromJson(Map<String, dynamic> json) {
    return Address(
      street: _text(json['street']),
      city: _text(json['city']),
      state: _text(json['state']),
      country: _text(json['country']),
      postalCode: _text(json['postalCode']),
    );
  }

  // To JSON
  Map<String, dynamic> toJson() {
    return {
      'street': street,
      'city': city,
      'state': state,
      'country': country,
      'postalCode': postalCode,
    };
  }
}

class NotificationPreferences {
  final bool email;
  final bool sms;

  NotificationPreferences({required this.email, required this.sms});

  // From JSON
  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      email: _boolOr(json['email'], true),
      sms: _boolOr(json['sms'], false),
    );
  }

  // To JSON
  Map<String, dynamic> toJson() {
    return {'email': email, 'sms': sms};
  }

  // copyWith for immutable updates (e.g., change one field without modifying original)
  NotificationPreferences copyWith({bool? email, bool? sms}) {
    return NotificationPreferences(
      email: email ?? this.email,
      sms: sms ?? this.sms,
    );
  }
}

class User {
  final String id;
  final String firstName;
  final String lastName;
  final String email;
  final String phoneNumber;
  final Address address;
  final NotificationPreferences notificationPreferences;
  final DateTime createdAt;

  /// Missing means the account predates verification and is already verified.
  final bool emailVerified;

  /// f is Fahrenheit. c is Celsius.
  final String temperatureUnit;

  /// "12" or "24". New accounts and missing values are 12-hour.
  final String timeFormat;

  /// cmap, navionics, or google_maps. Missing values are cmap.
  final String boatNavigation;

  /// True after the person checks "Don't show me this again" on the welcome dialog.
  final bool welcomeDismissed;

  /// Hours before an activity start that directions use the device.
  /// Missing values are 2. A plan may override this.
  final int directionsPreVisitHours;

  /// Hours after an activity start that directions still use the device.
  /// Missing values are 6. A plan may override this.
  final int directionsPostVisitHours;

  User({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.phoneNumber,
    required this.address,
    required this.notificationPreferences,
    required this.createdAt,
    this.emailVerified = true,
    this.temperatureUnit = 'f',
    this.timeFormat = '12',
    this.boatNavigation = 'cmap',
    this.welcomeDismissed = false,
    this.directionsPreVisitHours = defaultDirectionsPreVisitHours,
    this.directionsPostVisitHours = defaultDirectionsPostVisitHours,
  });

  // From JSON (for API responses)
  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: _text(json['_id'] ?? json['id']),
      firstName: _text(json['firstName']),
      lastName: _text(json['lastName']),
      email: _text(json['email']),
      phoneNumber: _text(json['phoneNumber']),
      address: Address.fromJson(_objectMap(json['address'])),
      notificationPreferences: NotificationPreferences.fromJson(
        _objectMap(json['notificationPreferences']),
      ),
      createdAt:
          DateTime.tryParse(_text(json['createdAt'])) ?? DateTime.now(),
      emailVerified: _boolOr(json['emailVerified'], true),
      temperatureUnit: _temperatureUnit(json['temperatureUnit']),
      timeFormat: _timeFormat(json['timeFormat']),
      boatNavigation: boatNavigationValue(json['boatNavigation']?.toString()),
      welcomeDismissed: _boolOr(json['welcomeDismissed'], false),
      directionsPreVisitHours: userDirectionsPreVisitHours(
        json['directionsPreVisitHours'],
      ),
      directionsPostVisitHours: userDirectionsPostVisitHours(
        json['directionsPostVisitHours'],
      ),
    );
  }

  // To JSON (for API sends)
  Map<String, dynamic> toJson() {
    return {
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'phoneNumber': phoneNumber,
      'address': address.toJson(),
      'notificationPreferences': notificationPreferences.toJson(),
      'temperatureUnit': temperatureUnit,
      'timeFormat': timeFormat,
      'boatNavigation': boatNavigation,
      'welcomeDismissed': welcomeDismissed,
      'directionsPreVisitHours': directionsPreVisitHours,
      'directionsPostVisitHours': directionsPostVisitHours,
    };
  }

  // copyWith for immutable updates (e.g., change one field without modifying original)
  User copyWith({
    String? id,
    String? firstName,
    String? lastName,
    String? email,
    String? phoneNumber,
    Address? address,
    NotificationPreferences? notificationPreferences,
    DateTime? createdAt,
    bool? emailVerified,
    String? temperatureUnit,
    String? timeFormat,
    String? boatNavigation,
    bool? welcomeDismissed,
    int? directionsPreVisitHours,
    int? directionsPostVisitHours,
  }) {
    return User(
      id: id ?? this.id,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      address: address ?? this.address,
      notificationPreferences:
          notificationPreferences ?? this.notificationPreferences,
      createdAt: createdAt ?? this.createdAt,
      emailVerified: emailVerified ?? this.emailVerified,
      temperatureUnit: temperatureUnit ?? this.temperatureUnit,
      timeFormat: timeFormat ?? this.timeFormat,
      boatNavigation: boatNavigation ?? this.boatNavigation,
      welcomeDismissed: welcomeDismissed ?? this.welcomeDismissed,
      directionsPreVisitHours:
          directionsPreVisitHours ?? this.directionsPreVisitHours,
      directionsPostVisitHours:
          directionsPostVisitHours ?? this.directionsPostVisitHours,
    );
  }
}

// Separate model for trip-specific roles (from trip_users collection)
class PlanUser {
  final String planId;
  final String userId;
  final UserRole role;

  PlanUser({required this.planId, required this.userId, required this.role});

  // From JSON
  factory PlanUser.fromJson(Map<String, dynamic> json) {
    return PlanUser(
      planId: json['planId'] ?? '',
      userId: json['userId'] ?? '',
      role: UserRole.values.firstWhere(
        (r) => r.toString().split('.').last == json['role'],
        orElse: () => UserRole.wanderer, // Default
      ),
    );
  }

  // To JSON
  Map<String, dynamic> toJson() {
    return {
      'planId': planId,
      'userId': userId,
      'role': role.toString().split('.').last,
    };
  }
}
