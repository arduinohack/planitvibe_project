import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:planitvibe_frontend/providers/invitation_provider.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/login_screen.dart';
import 'package:planitvibe_frontend/screens/signup_screen.dart';
import 'package:planitvibe_frontend/widgets/logout_action.dart';

class _LogoutUser extends UserProvider {
  int calls = 0;

  @override
  Future<void> logout() async {
    calls += 1;
  }
}

Future<void> _wide(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1100, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('the door icon logs out and opens login', (tester) async {
    await _wide(tester);
    final user = _LogoutUser();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<UserProvider>.value(value: user),
          ChangeNotifierProvider(create: (_) => PlanProvider()),
          ChangeNotifierProvider(create: (_) => InvitationProvider()),
        ],
        child: MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              title: const Text('People'),
              actions: const [LogoutAction()],
            ),
          ),
        ),
      ),
    );

    expect(find.byTooltip('Log out'), findsOneWidget);
    await tester.tap(find.byTooltip('Log out'));
    await tester.pumpAndSettle();

    expect(user.calls, 1);
    expect(find.text('Login to PlanItVibe'), findsOneWidget);
    expect(find.byTooltip('Log out'), findsNothing);
  });

  testWidgets('login and signup do not show log out', (tester) async {
    await _wide(tester);
    await tester.pumpWidget(
      ChangeNotifierProvider<UserProvider>(
        create: (_) => UserProvider(),
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('Log out'), findsNothing);

    await tester.pumpWidget(
      ChangeNotifierProvider<UserProvider>(
        create: (_) => UserProvider(),
        child: const MaterialApp(home: SignupScreen(showTurnstile: false)),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('Log out'), findsNothing);
  });
}
