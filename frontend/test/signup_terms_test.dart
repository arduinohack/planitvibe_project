import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/signup_screen.dart';

void main() {
  test('the terms link uses the current web host', () {
    expect(
      termsDocumentUri(
        page: Uri.parse('https://staging.planitvibe.com/signup?email=ada'),
        onWeb: true,
      ).toString(),
      'https://staging.planitvibe.com/terms',
    );
    expect(
      termsDocumentUri(
        page: Uri.parse('https://planitvibe.com/#/signup'),
        onWeb: true,
      ).toString(),
      'https://planitvibe.com/terms',
    );
    expect(
      termsDocumentUri(
        page: Uri.parse('http://localhost:54321/index.html'),
        onWeb: true,
      ).toString(),
      'http://localhost:54321/terms',
    );
  });

  test('a non-web run uses the API base host', () {
    expect(
      termsDocumentUri(
        page: Uri.parse('file:///app/signup'),
        apiBase: 'http://localhost:3000',
        onWeb: false,
      ).toString(),
      'http://localhost:3000/terms',
    );
    expect(
      termsDocumentUri(
        page: Uri.parse('http://localhost:54321/'),
        apiBase: 'https://staging.planitvibe.com',
        onWeb: false,
      ).toString(),
      'https://staging.planitvibe.com/terms',
    );
  });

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
