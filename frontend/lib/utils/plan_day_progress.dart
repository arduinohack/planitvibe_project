/// Waiting steps and failure text for Plan a day.
///
/// Status advances every [planDayWaitStepSeconds] while a proposal or
/// refinement is running. The last step stays until the call finishes.
/// These steps are display-only and do not control the timeout.
const int planDayWaitStepSeconds = 3;

const String planDayTimeoutMessage =
    'Plan a day timed out. You can try again or adjust the description.';

const planDayProposeSteps = <String>[
  'Sending your description…',
  'Planning the sequence…',
  'Checking times…',
  'Almost done…',
];

const planDayRefineSteps = <String>[
  'Sending your adjustment…',
  'Planning the sequence…',
  'Checking times…',
  'Almost done…',
];

String planDayWaitLabel(
  List<String> steps,
  int elapsedSeconds, {
  int stepSeconds = planDayWaitStepSeconds,
}) {
  if (steps.isEmpty) return 'Planning the sequence…';
  final interval = stepSeconds < 1 ? 1 : stepSeconds;
  var elapsed = elapsedSeconds;
  if (elapsed < 0) elapsed = 0;
  var index = elapsed ~/ interval;
  if (index >= steps.length) index = steps.length - 1;
  return steps[index];
}

bool planDayTimedOut({String? error, int? status}) {
  if (status == 504) return true;
  final lower = (error ?? '').toLowerCase();
  return lower.contains('timed out') || lower.contains('timeout');
}

String planDayFailureMessage({String? error, int? status}) {
  if (planDayTimedOut(error: error, status: status)) {
    return planDayTimeoutMessage;
  }
  final text = (error ?? '').trim();
  if (text == 'Insufficient AI credits') return 'Not enough AI credits.';
  if (text.isNotEmpty) return text;
  if (status != null && status != 200) {
    return 'Could not plan this day ($status)';
  }
  return 'No usable activities were proposed';
}
