import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:planitvibe_frontend/models/user.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/home_screen.dart';

class _QuietPlans extends PlanProvider {
  @override
  Future<int?> fetchPlans(String? token) async => 200;

  @override
  Future<int?> loadViewerRoles(String? token, String? userId) async => 200;
}

class _WelcomeUser extends UserProvider {
  _WelcomeUser({required bool dismissed, bool verified = true}) {
    setCurrentUser(
      User(
        id: 'user-1',
        firstName: 'Ada',
        lastName: 'Lovelace',
        email: 'ada@example.com',
        phoneNumber: '',
        address: Address(
          street: '',
          city: '',
          state: '',
          country: '',
          postalCode: '',
        ),
        notificationPreferences: NotificationPreferences(email: true, sms: false),
        createdAt: DateTime.utc(2026, 1, 1),
        welcomeDismissed: dismissed,
        emailVerified: verified,
      ),
    );
  }

  Map<String, dynamic>? saved;

  @override
  UserRole? get currentUserRole => UserRole.wanderer;

  @override
  Future<void> loadPlanAccess() async {}

  @override
  Future<void> updateUser(Map<String, dynamic> updates) async {
    saved = updates;
  }
}

Future<_WelcomeUser> _pumpHome(
  WidgetTester tester, {
  required bool dismissed,
  bool verified = true,
}) async {
  tester.view.physicalSize = const Size(1100, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final user = _WelcomeUser(dismissed: dismissed, verified: verified);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<UserProvider>.value(value: user),
        ChangeNotifierProvider<PlanProvider>(create: (_) => _QuietPlans()),
      ],
      child: const MaterialApp(home: HomeScreen()),
    ),
  );
  await tester.pump();
  return user;
}

void main() {
  testWidgets('the welcome dialog appears until it is dismissed', (tester) async {
    final user = await _pumpHome(tester, dismissed: false);

    expect(find.text(welcomeDialogTitle), findsOneWidget);
    expect(find.text(welcomeDismissLabel), findsOneWidget);
    expect(find.text(userGuidePdfUrl), findsOneWidget);
    expect(
      find.textContaining('https://staging.planitvibe.com', findRichText: true),
      findsWidgets,
    );
    expect(find.text('Close'), findsOneWidget);

    await tester.tap(find.text(welcomeDismissLabel));
    await tester.pump();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.text(welcomeDialogTitle), findsNothing);
    expect(user.saved, {'welcomeDismissed': true});
  });

  testWidgets('closing without the checkbox leaves the flag unchanged', (tester) async {
    final user = await _pumpHome(tester, dismissed: false);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.text(welcomeDialogTitle), findsNothing);
    expect(user.saved, isNull);
  });

  testWidgets('the welcome dialog stays hidden when already dismissed', (tester) async {
    await _pumpHome(tester, dismissed: true);

    expect(find.text(welcomeDialogTitle), findsNothing);
    expect(find.text('PlanItVibe'), findsOneWidget);
  });

  testWidgets('an unverified account does not see the welcome dialog', (tester) async {
    await _pumpHome(tester, dismissed: false, verified: false);

    expect(find.text(welcomeDialogTitle), findsNothing);
    expect(find.text('Check your email to verify your account'), findsOneWidget);
  });
}
