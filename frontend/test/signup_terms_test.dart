import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/signup_screen.dart';

void main() {
  testWidgets('Sign Up stays disabled until the terms box is checked', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: SignupScreen(showTurnstile: false)),
    );

    expect(
      find.textContaining('I agree to the', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Terms and Privacy Policy', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'I understand this is a beta test and features may change.',
        findRichText: true,
      ),
      findsOneWidget,
    );

    ElevatedButton signUpButton() {
      return tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Sign Up'),
      );
    }

    expect(signUpButton().onPressed, isNull);

    await tester.ensureVisible(find.byKey(const ValueKey('signup-terms')));
    await tester.tap(find.byKey(const ValueKey('signup-terms')));
    await tester.pump();

    expect(signUpButton().onPressed, isNotNull);
  });
}
