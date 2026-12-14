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
    final later = ActivityWeather.fromJson({
      'available': false,
      'reason': 'tooFar',
    });
    expect(later?.summary, 'Weather forecast not yet available');
    expect(later?.pdfLine, 'Weather forecast not yet available');
    expect(later?.available, isFalse);
    final past = ActivityWeather.fromJson({
      'available': false,
      'reason': 'past',
    });
    expect(past?.summary, 'Weather not available for past dates');
    expect(past?.pdfLine, 'Weather not available for past dates');
    expect(past?.available, isFalse);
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

  testWidgets('a far activity says the forecast is not yet available', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ActivityWeatherLine(weather: ActivityWeather.unavailable()),
        ),
      ),
    );
    expect(find.text('Weather forecast not yet available'), findsOneWidget);
    expect(find.byIcon(Icons.wb_sunny), findsNothing);
    expect(find.byIcon(Icons.nightlight), findsNothing);
  });

  testWidgets('a past activity says weather is not available', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ActivityWeatherLine(
            weather: ActivityWeather.unavailable(reason: 'past'),
          ),
        ),
      ),
    );
    expect(find.text('Weather not available for past dates'), findsOneWidget);
    expect(find.byIcon(Icons.wb_sunny), findsNothing);
    expect(find.byIcon(Icons.nightlight), findsNothing);
  });
}