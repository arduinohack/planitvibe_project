import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/config/constants.dart';
import 'package:planitvibe_frontend/utils/plan_day_progress.dart';

void main() {
  test('the client timeout is at least 90 seconds', () {
    expect(planDayTimeoutSeconds, greaterThanOrEqualTo(90));
  });

  test('proposal status advances every few seconds', () {
    expect(planDayWaitLabel(planDayProposeSteps, 0), 'Sending your description…');
    expect(planDayWaitLabel(planDayProposeSteps, 2), 'Sending your description…');
    expect(planDayWaitLabel(planDayProposeSteps, 3), 'Planning the sequence…');
    expect(planDayWaitLabel(planDayProposeSteps, 6), 'Checking times…');
    expect(planDayWaitLabel(planDayProposeSteps, 9), 'Almost done…');
    expect(planDayWaitLabel(planDayProposeSteps, 11), 'Almost done…');
  });

  test('after the initial steps the sheet waits on the model with elapsed seconds', () {
    expect(
      planDayWaitLabel(planDayProposeSteps, 12),
      'Waiting for the model… 12s',
    );
    expect(
      planDayWaitLabel(planDayProposeSteps, 25),
      'Waiting for the model… 25s',
    );
    expect(
      planDayWaitLabel(planDayProposeSteps, 26),
      'Waiting for the model… 26s',
    );
    expect(
      planDayWaitLabel(planDayRefineSteps, 12),
      'Waiting for the model… 12s',
    );
  });

  test('refinement starts with the adjustment status', () {
    expect(planDayWaitLabel(planDayRefineSteps, 0), 'Sending your adjustment…');
    expect(planDayWaitLabel(planDayRefineSteps, 3), 'Planning the sequence…');
    expect(planDayWaitLabel(planDayRefineSteps, 9), 'Almost done…');
  });

  test('timeout uses the retry message', () {
    expect(
      planDayFailureMessage(error: 'Plan a day timed out', status: 504),
      planDayTimeoutMessage,
    );
    expect(
      planDayFailureMessage(status: 504),
      'Plan a day timed out. You can try again or adjust the description.',
    );
  });

  test('other failures keep the server reason', () {
    expect(
      planDayFailureMessage(
        error: 'The model response could not be read',
        status: 502,
      ),
      'The model response could not be read',
    );
    expect(
      planDayFailureMessage(
        error: 'The AI service returned status 503',
        status: 502,
      ),
      'The AI service returned status 503',
    );
    expect(
      planDayFailureMessage(error: 'Insufficient AI credits', status: 402),
      'Not enough AI credits.',
    );
    expect(planDayFailureMessage(status: 500), 'Could not plan this day (500)');
  });
}
