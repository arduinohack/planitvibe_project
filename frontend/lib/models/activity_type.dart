import 'package:flutter/material.dart'; // For IconData in extension

// Enum for activity types (categories for flights, hotels, etc.)
enum ActivityType {
  flight,
  // Stored activity type. The name has to stay train_ferry.
  // ignore: constant_identifier_names
  train_ferry,
  carRental,
  carService,
  drive,
  boating,
  publicTransport,
  walkingOrCycling,
  taxi,
  bus,
  walk,
  ferry,
  dining, // more of a formal reservation vs walk in meal
  // Stored value. The picker label is Hotel/Lodging.
  lodging,
  tour,
  activity,
  meal,
  transport,
  attraction,
  cruise,
  setup,
  ceremony,
  reception,
  shuttle,
  vendor,
  custom,
}

// Define a mapping of ActivityType to IconData and serviceProviderLabel
extension ActivityTypeExtension on ActivityType {
  static const Map<
    ActivityType,
    ({
      IconData icon,
      bool spPresence,
      String activityLabel,
      String serviceProviderLabel,
      String bookingReferenceLabel,
    })
  >
  _activityTypeData = {
    ActivityType.flight: (
      icon: Icons.flight,
      spPresence: true,
      activityLabel: 'Flight',
      serviceProviderLabel: 'Airline',
      bookingReferenceLabel: 'PNR (reservation)',
    ),
    ActivityType.train_ferry: (
      icon: Icons.train,
      spPresence: true,
      activityLabel: 'Train/Ferry',
      serviceProviderLabel: 'Rail Operator',
      bookingReferenceLabel: 'PNR (reservation)',
    ),
    ActivityType.carRental: (
      icon: Icons.car_rental,
      spPresence: true,
      activityLabel: 'Car Rental',
      serviceProviderLabel: 'Car Rental Agency',
      bookingReferenceLabel: 'Reservation Number',
    ),
    ActivityType.carService: (
      icon: Icons.directions_car,
      spPresence: true,
      activityLabel: 'Car Service',
      serviceProviderLabel: 'Car Service Provider',
      bookingReferenceLabel: 'Booking ID',
    ),
    ActivityType.drive: (
      icon: Icons.directions_car,
      spPresence: false,
      activityLabel: 'Drive (Self)',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.boating: (
      icon: Icons.sailing,
      spPresence: false,
      activityLabel: 'Boating',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.publicTransport: (
      icon: Icons.directions_transit,
      spPresence: false,
      activityLabel: 'Public Transport',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.walkingOrCycling: (
      icon: Icons.directions_walk,
      spPresence: false,
      activityLabel: 'Walking/Cycling',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.taxi: (
      icon: Icons.local_taxi,
      spPresence: false,
      activityLabel: 'Taxi',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.bus: (
      icon: Icons.directions_bus,
      spPresence: true,
      activityLabel: 'Bus',
      serviceProviderLabel: 'Bus Operator',
      bookingReferenceLabel: 'Ticket Number',
    ),
    ActivityType.walk: (
      icon: Icons.directions_walk,
      spPresence: false,
      activityLabel: 'Walk',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.ferry: (
      icon: Icons.directions_ferry,
      spPresence: true,
      activityLabel: 'Ferry',
      serviceProviderLabel: 'Ferry Operator',
      bookingReferenceLabel: 'Booking Number',
    ),
    ActivityType.dining: (
      icon: Icons.dining,
      spPresence: false,
      activityLabel: 'Dining',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.lodging: (
      icon: Icons.hotel,
      spPresence: true,
      activityLabel: 'Hotel/Lodging',
      serviceProviderLabel: 'Confirmation Number',
      bookingReferenceLabel: '',
    ),
    ActivityType.tour: (
      icon: Icons.tour,
      spPresence: true,
      activityLabel: 'Tour',
      serviceProviderLabel: 'Tour Operator',
      bookingReferenceLabel: '',
    ),
    ActivityType.activity: (
      icon: Icons.local_activity,
      spPresence: false,
      activityLabel: 'Activity',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.meal: (
      icon: Icons.restaurant,
      spPresence: false,
      activityLabel: 'Meal',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.transport: (
      icon: Icons.emoji_transportation,
      spPresence: true,
      activityLabel: 'Transportation',
      serviceProviderLabel: 'Transportation Provider',
      bookingReferenceLabel: 'PNR',
    ),
    ActivityType.attraction: (
      icon: Icons.attractions,
      spPresence: false,
      activityLabel: 'Attraction',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
    ActivityType.cruise: (
      icon: Icons.directions_boat,
      spPresence: true,
      activityLabel: 'Cruise',
      serviceProviderLabel: 'Cruise Line',
      bookingReferenceLabel: 'Booking Number',
    ),
    ActivityType.shuttle: (
      icon: Icons.airport_shuttle,
      spPresence: false,
      activityLabel: 'Shuttle',
      serviceProviderLabel: '',
      bookingReferenceLabel: 'Booking reference',
    ),
    ActivityType.custom: (
      icon: Icons.category,
      spPresence: false,
      activityLabel: 'Custom',
      serviceProviderLabel: '',
      bookingReferenceLabel: '',
    ),
  };

  /// Getter for activity service provider presence
  bool get spPresence => _activityTypeData[this]!.spPresence;

  /// Getter for activityLabel
  String get activityLabel => _activityTypeData[this]!.activityLabel;

  /// Getter for IconData
  IconData get icon => _activityTypeData[this]!.icon;

  // Getter for serviceProviderLabel
  String get serviceProviderLabel => _activityTypeData[this]!.serviceProviderLabel;

  // Getter for bookingReferenceLabel
  String get bookingReferenceLabel =>
      _activityTypeData[this]!.bookingReferenceLabel;
}
