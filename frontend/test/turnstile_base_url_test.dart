import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/screens/signup_screen.dart';

void main() {
  test('mobile uses the API origin', () {
    expect(
      resolveTurnstileBaseUrl(
        web: false,
        apiBase: 'https://staging.planitvibe.com',
        webOrigin: 'http://localhost:8080',
      ),
      'https://staging.planitvibe.com',
    );
    expect(
      resolveTurnstileBaseUrl(
        web: false,
        apiBase: 'https://planitvibe.com',
        webOrigin: 'http://localhost:8080',
      ),
      'https://planitvibe.com',
    );
    expect(
      resolveTurnstileBaseUrl(
        web: false,
        apiBase: 'https://staging.planitvibe.com/api/',
        webOrigin: 'http://localhost:8080',
      ),
      'https://staging.planitvibe.com',
    );
    expect(
      resolveTurnstileBaseUrl(
        web: false,
        apiBase: 'http://10.0.2.2:3000',
        webOrigin: 'http://localhost:8080',
      ),
      'http://10.0.2.2:3000',
    );
  });

  test('an unusable API base falls back to the production origin', () {
    for (final apiBase in ['', '   ', 'planitvibe.com', 'ftp://planitvibe.com', 'https://']) {
      expect(
        resolveTurnstileBaseUrl(
          web: false,
          apiBase: apiBase,
          webOrigin: 'https://staging.planitvibe.com',
        ),
        'https://planitvibe.com',
        reason: apiBase,
      );
    }
  });

  test('web keeps the page origin', () {
    expect(
      resolveTurnstileBaseUrl(
        web: true,
        apiBase: 'https://staging.planitvibe.com',
        webOrigin: 'https://app.example.com',
      ),
      'https://app.example.com',
    );
  });
}
