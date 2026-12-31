/// Review-list clocks for Plan a day.
///
/// Included activities chain from [dayStart]: each later start is the previous
/// included end. An unchecked activity keeps a clock at the current cursor and
/// does not move the later included starts. Duration edits keep the start and
/// set the end to start plus duration.
class PlanDayClockInput {
  final bool included;
  final int? durationMinutes;

  const PlanDayClockInput({
    required this.included,
    required this.durationMinutes,
  });
}

class PlanDayClock {
  final DateTime start;
  final DateTime end;

  const PlanDayClock({required this.start, required this.end});
}

List<PlanDayClock?> chainPlanDayClocks({
  required DateTime? dayStart,
  required List<PlanDayClockInput> items,
}) {
  final clocks = List<PlanDayClock?>.filled(items.length, null);
  if (dayStart == null) return clocks;
  var cursor = dayStart.toUtc();
  for (var index = 0; index < items.length; index++) {
    final minutes = items[index].durationMinutes;
    if (minutes == null || minutes < 0) continue;
    final start = cursor;
    final end = start.add(Duration(minutes: minutes));
    clocks[index] = PlanDayClock(start: start, end: end);
    if (items[index].included) cursor = end;
  }
  return clocks;
}
