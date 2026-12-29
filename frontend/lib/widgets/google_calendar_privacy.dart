import 'package:flutter/material.dart';

import '../utils/google_calendar_copy.dart';

class GoogleCalendarPrivacyCopy extends StatelessWidget {
  const GoogleCalendarPrivacyCopy({super.key});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 13,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(googleCalendarBusyOnlyCopy, style: style),
        const SizedBox(height: 4),
        Text(googleCalendarDisconnectCopy, style: style),
        const SizedBox(height: 4),
        Text(googleCalendarOrganizersCopy, style: style),
      ],
    );
  }
}
