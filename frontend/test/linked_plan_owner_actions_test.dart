import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/plan.dart';

Plan _plan({
  required String ownerId,
  String sourcePlanId = '',
  bool trialReadOnly = false,
}) {
  return Plan.fromJson({
    'id': 'plan-1',
    'type': 'trip',
    'name': 'My Paris',
    'ownerId': ownerId,
    'createdAt': '2026-01-01T00:00:00.000Z',
    'sourcePlanId': sourcePlanId,
    'trialReadOnly': trialReadOnly,
  });
}

void main() {
  test('the linked-plan owner sees Edit and Delete when stored as Guest', () {
    final plan = _plan(ownerId: 'sam', sourcePlanId: 'source-1');
    expect(isLinkedPlanOwner(plan, 'sam'), isTrue);
    expect(
      canShowPlanEdit(plan: plan, storedRole: 'Guest', userId: 'sam'),
      isTrue,
    );
    expect(
      canShowPlanDelete(
        plan: plan,
        storedRole: 'Guest',
        userId: 'sam',
        readOnly: true,
      ),
      isTrue,
    );
  });

  test('the linked-plan owner sees Edit and Delete after the trial', () {
    final plan = _plan(ownerId: 'sam', sourcePlanId: 'source-1');
    expect(
      canShowPlanEdit(plan: plan, storedRole: 'Owner', userId: 'sam'),
      isTrue,
    );
    expect(
      canShowPlanDelete(
        plan: plan,
        storedRole: 'Owner',
        userId: 'sam',
        readOnly: true,
      ),
      isTrue,
    );
  });

  test('other guests do not see Edit or Delete on a linked plan', () {
    final plan = _plan(ownerId: 'sam', sourcePlanId: 'source-1');
    expect(isLinkedPlanOwner(plan, 'gus'), isFalse);
    expect(
      canShowPlanEdit(plan: plan, storedRole: 'Guest', userId: 'gus'),
      isFalse,
    );
    expect(
      canShowPlanDelete(
        plan: plan,
        storedRole: 'Guest',
        userId: 'gus',
        readOnly: false,
      ),
      isFalse,
    );
  });

  test('an owner of an ordinary plan still loses Delete after the trial', () {
    final plan = _plan(ownerId: 'ada');
    expect(
      canShowPlanDelete(
        plan: plan,
        storedRole: 'Owner',
        userId: 'ada',
        readOnly: true,
      ),
      isFalse,
    );
    expect(
      canShowPlanEdit(plan: plan, storedRole: 'Owner', userId: 'ada'),
      isTrue,
    );
  });

  test('a guest does not see Edit or Delete on an ordinary plan', () {
    final plan = _plan(ownerId: 'ada');
    expect(
      canShowPlanEdit(plan: plan, storedRole: 'Guest', userId: 'sam'),
      isFalse,
    );
    expect(
      canShowPlanDelete(
        plan: plan,
        storedRole: 'Guest',
        userId: 'sam',
        readOnly: false,
      ),
      isFalse,
    );
  });
}
