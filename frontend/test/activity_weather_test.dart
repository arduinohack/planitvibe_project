import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_weather.dart';
import 'package:planitvibe_frontend/widgets/activity_weather_line.dart';

void main() {
  test('parses a weather object and ignores a missing one', () {
    final activity = Activity.fromJson({
      'name': 'Louvre',
      'planId': 'plan-1',
      'weather': {
        'feelsLike': 72,
        'unit': 'f',
        'condition': 'partlyCloudy',
        'isNight': false,
        'wind': 'lightBreeze',
      },
    });
    expect(activity.weather?.summary, '72°F · Partly cloudy · Light breeze');
    expect(activity.weather?.pdfLine, '72°F · Partly cloudy · Light breeze');
    expect(
      ActivityWeather.fromJson({
        'feelsLike': 64,
        'unit': 'f',
        'condition': 'clear',
        'isNight': true,
        'wind': 'gusty',
      })?.pdfLine,
      'Night · 64°F · Clear · Gusty',
    );
    expect(
      Activity.fromJson({'name': 'Note', 'planId': 'plan-1'}).weather,
      isNull,
    );
    expect(ActivityWeather.fromJson({'feelsLike': 10}), isNull);
  });

  testWidgets('a day activity shows the sun and a night activity shows the moon', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ActivityWeatherLine(
                weather: ActivityWeather(
                  feelsLike: 72,
                  unit: 'f',
                  condition: 'partlyCloudy',
                  isNight: false,
                  wind: 'lightBreeze',
                ),
              ),
              ActivityWeatherLine(
                weather: ActivityWeather(
                  feelsLike: 18,
                  unit: 'c',
                  condition: 'clear',
                  isNight: true,
                  wind: 'gusty',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('72°F · Partly cloudy · Light breeze'), findsOneWidget);
    expect(find.text('18°C · Clear · Gusty'), findsOneWidget);
    expect(find.byIcon(Icons.wb_sunny), findsOneWidget);
    expect(find.byIcon(Icons.nightlight), findsOneWidget);
  });
}