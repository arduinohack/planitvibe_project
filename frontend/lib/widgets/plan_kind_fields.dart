import 'package:flutter/material.dart';

import '../utils/event_rooms.dart';

/// Required Trip or Event choice. Trip stores `trip`. Event stores `plan`.
class PlanTypeChoice extends StatelessWidget {
  final String type;
  final ValueChanged<String> onChanged;

  const PlanTypeChoice({
    super.key,
    required this.type,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: 'trip', label: Text('Trip')),
        ButtonSegment(value: 'plan', label: Text('Event')),
      ],
      selected: {canonicalPlanType(type)},
      onSelectionChanged: (next) {
        if (next.isEmpty) return;
        onChanged(next.first);
      },
    );
  }
}

/// Trip or Event, then the shared place field.
/// [roomLabel] is the event room-label field. It is hidden for a trip.
class PlanKindFields extends StatelessWidget {
  final String type;
  final ValueChanged<String> onChanged;
  final TextEditingController place;
  final TextEditingController? roomLabel;

  const PlanKindFields({
    super.key,
    required this.type,
    required this.onChanged,
    required this.place,
    this.roomLabel,
  });

  @override
  Widget build(BuildContext context) {
    final eventPlan = isEventPlan(type);
    final room = roomLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PlanTypeChoice(type: type, onChanged: onChanged),
        const SizedBox(height: 12),
        TextField(
          controller: place,
          decoration: InputDecoration(labelText: planPlaceLabel(type)),
        ),
        if (room != null && eventPlan) ...[
          const SizedBox(height: 12),
          TextField(
            controller: room,
            decoration: const InputDecoration(
              labelText: 'Room label',
              hintText: 'Room, Hall, Bridge…',
            ),
          ),
        ],
      ],
    );
  }
}
