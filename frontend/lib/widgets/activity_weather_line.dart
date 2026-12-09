import 'package:flutter/material.dart';

import '../models/activity_weather.dart';

/// Sun while the activity overlaps daylight, moon when it is night.
class ActivityWeatherLine extends StatelessWidget {
  final ActivityWeather weather;

  const ActivityWeatherLine({super.key, required this.weather});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            weather.isNight ? Icons.nightlight : Icons.wb_sunny,
            key: const Key('activity-weather-icon'),
            size: 18,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              weather.summary,
              key: const Key('activity-weather'),
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
