import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/plan.dart';
import 'package:planitvibe_frontend/models/user.dart';
import 'package:planitvibe_frontend/utils/directions_window.dart';

void main() {
  final start = DateTime.utc(2026, 7, 1, 15);

  bool at({
    required DateTime now,
    int pre = 2,
    int post = 6,
    bool prior = true,
    DateTime? activityStart,
    bool useStart = true,
  }) {
    return directionsUseDeviceLocation(
      start: useStart ? (activityStart ?? start) : null,
      hasPriorStop: prior,
      preHours: pre,
      postHours: post,
      now: now,
    );
  }

  test('the device is used only inside the pre-visit and post-visit windows', () {
    expect(
      at(now: start.subtract(const Duration(hours: 2, seconds: 1))),
      isFalse,
    );
    expect(at(now: start.subtract(const Duration(hours: 2))), isTrue);
    expect(at(now: start.subtract(const Duration(hours: 1))), isTrue);
    expect(at(now: start), isTrue);
    expect(at(now: start.add(const Duration(hours: 3))), isTrue);
    expect(at(now: start.add(const Duration(hours: 6))), isTrue);
    expect(
      at(now: start.add(const Duration(hours: 6, seconds: 1))),
      isFalse,
    );
    expect(
      at(now: start.subtract(const Duration(days: 2)), prior: false),
      isTrue,
    );
    expect(
      at(now: start.add(const Duration(days: 2)), useStart: false),
      isTrue,
    );
    expect(at(now: start, pre: 0, post: 0), isTrue);
    expect(
      at(now: start.add(const Duration(seconds: 1)), pre: 0, post: 0),
      isFalse,
    );
    expect(
      at(now: start.subtract(const Duration(hours: 1)), pre: -4, post: 6),
      isFalse,
    );
  });

  test('a missing post-visit value is 6 and a plan number wins, including 0', () {
    expect(defaultDirectionsPreVisitHours, 2);
    expect(defaultDirectionsPostVisitHours, 6);
    expect(
      effectiveDirectionsHours(planHours: null, userHours: 2),
      2,
    );
    expect(
      effectiveDirectionsHours(planHours: 0, userHours: 2),
      0,
    );
    expect(
      effectiveDirectionsPostVisitHours(planHours: null, userHours: 6),
      6,
    );
    expect(
      effectiveDirectionsPostVisitHours(planHours: 4, userHours: 6),
      4,
    );
    expect(
      effectiveDirectionsPostVisitHours(planHours: 0, userHours: 6),
      0,
    );
    expect(
      effectiveDirectionsPostVisitHours(planHours: null, userHours: -2),
      0,
    );
    expect(userDirectionsPostVisitHours(null), 6);
    expect(userDirectionsPostVisitHours(-3), 0);
    expect(planDirectionsPostVisitHours(null), isNull);
    expect(planDirectionsPostVisitHours(0), 0);
    expect(planDirectionsPostVisitHours(-1), isNull);

    final user = User.fromJson({
      '_id': 'user-1',
      'firstName': 'Ada',
      'lastName': 'Lovelace',
      'email': 'ada@example.com',
    });
    expect(user.directionsPreVisitHours, 2);
    expect(user.directionsPostVisitHours, 6);

    final saved = User.fromJson({
      '_id': 'user-1',
      'firstName': 'Ada',
      'lastName': 'Lovelace',
      'email': 'ada@example.com',
      'directionsPostVisitHours': 8,
    });
    expect(saved.directionsPostVisitHours, 8);

    final plan = Plan.fromJson({
      'id': 'plan-1',
      'type': 'trip',
      'name': 'Paris',
      'ownerId': 'user-1',
      'createdAt': '2026-01-01T00:00:00.000Z',
    });
    expect(plan.directionsPreVisitHours, isNull);
    expect(plan.directionsPostVisitHours, isNull);

    final overridden = Plan.fromJson({
      'id': 'plan-1',
      'type': 'trip',
      'name': 'Paris',
      'ownerId': 'user-1',
      'createdAt': '2026-01-01T00:00:00.000Z',
      'directionsPostVisitHours': 0,
    });
    expect(overridden.directionsPostVisitHours, 0);
  });
}
