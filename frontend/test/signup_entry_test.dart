import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/main.dart';
import 'package:planitvibe_frontend/screens/cold_start_gate.dart';
import 'package:planitvibe_frontend/screens/login_screen.dart';
import 'package:planitvibe_frontend/screens/signup_screen.dart';
import 'package:planitvibe_frontend/screens/verify_email_screen.dart';

void main() {
  test('a signup link opens signup with the email filled in', () {
    final page = authHomeFor(
      Uri.parse('https://staging.planitvibe.com/signup?email=ada%40example.com'),
    );
    expect(page, isA<SignupScreen>());
    expect((page as SignupScreen).email, 'ada@example.com');
  });

  test('the site root stays off signup', () {
    final page = authHomeFor(Uri.parse('https://staging.planitvibe.com/'));
    // Phones open the biometric gate. Web and desktop open login.
    expect(page, anyOf(isA<LoginScreen>(), isA<ColdStartGate>()));
    expect(page, isNot(isA<SignupScreen>()));
  });

  test('a verification link still opens verification', () {
    final page = authHomeFor(
      Uri.parse('https://staging.planitvibe.com/verify-email?token=abc'),
    );
    expect(page, isA<VerifyEmailScreen>());
  });
}
