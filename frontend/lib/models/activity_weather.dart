class ActivityWeather {
  final bool available;
  final String reason;
  final int feelsLike;
  final String unit;
  final String condition;
  final bool isNight;
  final String wind;

  const ActivityWeather({
    this.available = true,
    this.reason = '',
    required this.feelsLike,
    required this.unit,
    required this.condition,
    required this.isNight,
    required this.wind,
  });

  const ActivityWeather.unavailable({this.reason = 'tooFar'})
    : available = false,
      feelsLike = 0,
      unit = 'f',
      condition = 'cloudy',
      isNight = false,
      wind = 'still';

  static ActivityWeather? fromJson(dynamic json) {
    if (json is! Map) return null;
    if (json['available'] == false) {
      final reason = json['reason']?.toString().trim() ?? '';
      if (reason == 'tooFar' || reason == 'past') {
        return ActivityWeather.unavailable(reason: reason);
      }
      return null;
    }
    final feels = json['feelsLike'];
    final unit = json['unit']?.toString().trim().toLowerCase();
    final condition = json['condition']?.toString().trim();
    final wind = json['wind']?.toString().trim();
    if (feels is! num || unit == null || condition == null || wind == null) {
      return null;
    }
    if (unit != 'f' && unit != 'c') return null;
    if (condition != 'clear' &&
        condition != 'partlyCloudy' &&
        condition != 'cloudy') {
      return null;
    }
    if (wind != 'still' &&
        wind != 'lightBreeze' &&
        wind != 'windy' &&
        wind != 'gusty') {
      return null;
    }
    return ActivityWeather(
      feelsLike: feels.round(),
      unit: unit,
      condition: condition,
      isNight: json['isNight'] == true,
      wind: wind,
    );
  }

  String get temperatureLabel => '$feelsLike°${unit == 'c' ? 'C' : 'F'}';

  String get summary {
    if (!available) {
      if (reason == 'past') return 'Weather not available for past dates';
      return 'Weather forecast not yet available';
    }
    return '$temperatureLabel · ${conditionText(condition)} · ${windText(wind)}';
  }

  /// Screen labels, with Night when the activity is after sunset.
  String get pdfLine {
    if (!available) return summary;
    return isNight ? 'Night · $summary' : summary;
  }
}

String conditionText(String condition) {
  switch (condition) {
    case 'clear':
      return 'Clear';
    case 'partlyCloudy':
      return 'Partly cloudy';
    default:
      return 'Cloudy';
  }
}

String windText(String wind) {
  switch (wind) {
    case 'lightBreeze':
      return 'Light breeze';
    case 'windy':
      return 'Windy';
    case 'gusty':
      return 'Gusty';
    default:
      return 'Still';
  }
}
