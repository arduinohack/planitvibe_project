import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/home_screen.dart';
import 'package:planitvibe_frontend/screens/verify_email_screen.dart';

class _ScriptedVerifier extends UserProvider {
  _ScriptedVerifier(this.result);

  final String? result;

  @override
  Future<String?> verifyEmail(String token) async => result;
}

Future<void> _pump(WidgetTester tester, String? result) async {
  tester.view.physicalSize = const Size(1100, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<UserProvider>(
      create: (_) => _ScriptedVerifier(result),
      child: const MaterialApp(
        home: VerifyEmailScreen(token: 'link-token'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a verified email offers login and then opens it', (tester) async {
    await _pump(tester, null);

    expect(find.text(emailVerifiedMessage), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
    expect(find.text(welcomeDialogTitle), findsNothing);

    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();

    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Verify email'), findsNothing);
  });

  testWidgets('a verified email opens login after the delay', (tester) async {
    await _pump(tester, null);

    await tester.pump(emailVerifiedRedirectDelay);
    await tester.pumpAndSettle();

    expect(find.text('Login'), findsOneWidget);
  });

  testWidgets('a failed link stays on the error and hides login', (tester) async {
    await _pump(tester, 'Invalid or expired verification link.');

    expect(find.text('Invalid or expired verification link.'), findsOneWidget);
    expect(find.text('Log in'), findsNothing);
    expect(find.text(welcomeDialogTitle), findsNothing);

    await tester.pump(emailVerifiedRedirectDelay);
    await tester.pump();

    expect(find.text('Verify email'), findsOneWidget);
    expect(find.text('Login'), findsNothing);
  });
}
