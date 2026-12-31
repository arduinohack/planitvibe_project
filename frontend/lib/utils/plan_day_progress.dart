/// Waiting steps and failure text for Plan a day.
///
/// Status advances every [planDayWaitStepSeconds] while a proposal or
/// refinement is running. After the initial steps, the sheet shows that it is
/// waiting on the model, with elapsed seconds. These labels are display-only
/// and do not control the timeout.
const int planDayWaitStepSeconds = 3;

const String planDayWaitingForModel = 'Waiting for the model…';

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
  final interval = stepSeconds < 1 ? 1 : stepSeconds;
  var elapsed = elapsedSeconds;
  if (elapsed < 0) elapsed = 0;
  if (steps.isEmpty) {
    return elapsed == 0
        ? 'Planning the sequence…'
        : '$planDayWaitingForModel ${elapsed}s';
  }
  final stepWindow = steps.length * interval;
  if (elapsed < stepWindow) {
    return steps[elapsed ~/ interval];
  }
  return '$planDayWaitingForModel ${elapsed}s';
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
