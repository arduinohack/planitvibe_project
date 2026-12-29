import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/models/activity.dart';
import 'package:planitvibe_frontend/models/activity_type.dart';
import 'package:planitvibe_frontend/screens/plan_detail_screen.dart';

void main() {
  Future<void> pumpStay(
    WidgetTester tester, {
    required Activity activity,
    bool readOnly = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    await tester.pumpWidget(
      MaterialApp(
        home: ActivityFormDialog(
          title: readOnly ? 'Activity' : 'Edit Activity',
          actionLabel: 'Save',
          planTimeZone: 'UTC',
          readOnly: readOnly,
          activity: activity,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Activity stay({
    required ActivityType type,
    required String typeLabel,
    bool ignoreOverlaps = false,
  }) {
    return Activity(
      planId: 'plan-1',
      name: 'Harbor Inn',
      type: type,
      typeLabel: typeLabel,
      startTime: DateTime.utc(2030, 6, 1, 15),
      endTime: DateTime.utc(2030, 6, 4, 11),
      startTimeZone: 'UTC',
      endTimeZone: 'UTC',
      ignoreOverlaps: ignoreOverlaps,
    );
  }

  testWidgets('Hotel/Lodging and Cruise show Ignore overlaps with this stay', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpStay(
      tester,
      activity: stay(type: ActivityType.lodging, typeLabel: 'lodging'),
    );
    expect(find.text('Ignore overlaps with this stay'), findsOneWidget);
    final box = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('ignore-overlaps-stay')),
    );
    expect(box.value, isFalse);
    expect(box.onChanged, isNotNull);

    await tester.tap(find.byKey(const ValueKey('ignore-overlaps-stay')));
    await tester.pump();
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('ignore-overlaps-stay')),
          )
          .value,
      isTrue,
    );
  });

  testWidgets('Cruise shows the stay overlap control', (tester) async {
    addTearDown(tester.view.reset);
    await pumpStay(
      tester,
      activity: stay(
        type: ActivityType.cruise,
        typeLabel: 'cruise',
        ignoreOverlaps: true,
      ),
    );
    expect(find.text('Ignore overlaps with this stay'), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('ignore-overlaps-stay')),
          )
          .value,
      isTrue,
    );
  });

  testWidgets('a guest can see the stay setting and cannot change it', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpStay(
      tester,
      readOnly: true,
      activity: stay(
        type: ActivityType.lodging,
        typeLabel: 'lodging',
        ignoreOverlaps: true,
      ),
    );
    final box = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('ignore-overlaps-stay')),
    );
    expect(box.value, isTrue);
    expect(box.onChanged, isNull);
  });

  testWidgets('Dining does not show Ignore overlaps with this stay', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await pumpStay(
      tester,
      activity: Activity(
        planId: 'plan-1',
        name: 'Dinner',
        type: ActivityType.dining,
        typeLabel: 'dining',
        startTime: DateTime.utc(2030, 6, 2, 19),
        endTime: DateTime.utc(2030, 6, 2, 21),
        startTimeZone: 'UTC',
        endTimeZone: 'UTC',
      ),
    );
    expect(find.text('Ignore overlaps with this stay'), findsNothing);
  });
}
