import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/plan_member.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

PlanMember _member(String role, String status) {
  return PlanMember(
    name: role,
    email: '$role@example.com',
    role: role,
    status: status,
  );
}

void main() {
  test('Suggest a Place is offered only for the listed activity types', () {
    for (final type in [
      'activity',
      'Activity',
      'attraction',
      'ceremony',
      'dining',
      'reception',
      'tour',
    ]) {
      expect(activityTypeOffersPlaceSuggest(type), isTrue, reason: type);
    }
    for (final type in ['lodging', 'hotel', 'flight', 'drive', 'custom', 'shuttle', '']) {
      expect(activityTypeOffersPlaceSuggest(type), isFalse, reason: type);
    }
  });

  test('the poll icon needs an accepted Co-Planner or Guest', () {
    expect(planHasPollAudience(const []), isFalse);
    expect(
      planHasPollAudience([_member('Owner', 'accepted')]),
      isFalse,
    );
    expect(
      planHasPollAudience([_member('Guest', 'pending')]),
      isFalse,
    );
    expect(
      planHasPollAudience([_member('Collaborator', 'rejected')]),
      isFalse,
    );
    expect(
      planHasPollAudience([
        _member('Owner', 'accepted'),
        _member('Guest', 'accepted'),
      ]),
      isTrue,
    );
    expect(
      planHasPollAudience([_member('Collaborator', 'accepted')]),
      isTrue,
    );
    expect(
      planHasPollAudience([_member('Wanderer', 'accepted')]),
      isTrue,
    );
  });
}
