import 'package:flutter/material.dart';

/// Small itinerary-card icon for a stored activity type.
IconData activityTypeIcon(String type) {
  switch (type.trim().toLowerCase()) {
    case 'flight':
      return Icons.flight;
    case 'train_ferry':
    case 'train':
    case 'trainferry':
      return Icons.train;
    case 'public_transport':
    case 'publictransport':
    case 'bus':
      return Icons.directions_bus;
    case 'walking_or_cycling':
    case 'walkingorcycling':
    case 'walk':
      return Icons.directions_walk;
    case 'drive':
    case 'car':
      return Icons.directions_car;
    case 'car_service':
    case 'carservice':
    case 'taxi':
      return Icons.local_taxi;
    case 'boating':
      return Icons.sailing;
    case 'ferry':
      return Icons.directions_ferry;
    case 'cruise':
      return Icons.directions_boat;
    case 'lodging':
    case 'hotel':
      return Icons.hotel;
    case 'dining':
    case 'meal':
      return Icons.restaurant;
    case 'tour':
      return Icons.hiking;
    case 'activity':
      return Icons.local_activity;
    case 'attraction':
      return Icons.museum;
    case 'ceremony':
    case 'reception':
      return Icons.celebration;
    case 'shuttle':
      return Icons.airport_shuttle;
    default:
      return Icons.event;
  }
}
