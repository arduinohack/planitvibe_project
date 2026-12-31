import 'package:cloudflare_turnstile/cloudflare_turnstile.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/constants.dart';
import '../providers/user_provider.dart'; // For signup
import 'auth_landing.dart';
import 'login_screen.dart'; // Navigate to login after success

bool _isHttpOrigin(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  return (scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty;
}

Uri _termsOnOrigin(Uri origin) {
  return Uri(
    scheme: origin.scheme,
    host: origin.host,
    port: origin.hasPort ? origin.port : null,
    path: '/terms',
  );
}

/// Terms page on the same host as this app.
/// Flutter web uses the current page. Other runs use the API_BASE host.
Uri termsDocumentUri({Uri? page, String? apiBase, bool? onWeb}) {
  final current = page ?? Uri.base;
  final web = onWeb ?? kIsWeb;
  if (web && _isHttpOrigin(current)) return _termsOnOrigin(current);
  final api = Uri.tryParse((apiBase ?? backendBaseUrl).trim());
  if (api != null && _isHttpOrigin(api)) return _termsOnOrigin(api);
  return Uri.parse('http://localhost:3000/terms');
}

bool isSignupLocation(Uri uri) {
  final path = uri.path;
  return path == '/signup' || path.endsWith('/signup');
}

const _turnstileFallbackBaseUrl = 'https://planitvibe.com';

/// Origin of an http(s) API base. Null when [value] is not a usable URL.
String? turnstileApiOrigin(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  if (uri.host.isEmpty) return null;
  try {
    return uri.origin;
  } catch (_) {
    return null;
  }
}

/// Web keeps the page origin. Mobile uses the API origin, then the fallback.
String resolveTurnstileBaseUrl({
  required bool web,
  required String apiBase,
  required String webOrigin,
}) {
  if (web) return webOrigin;
  return turnstileApiOrigin(apiBase) ?? _turnstileFallbackBaseUrl;
}

class SignupScreen extends StatefulWidget {
  final String? email;

  /// Widget tests pass false so they do not open the Turnstile web view.
  final bool showTurnstile;

  const SignupScreen({super.key, this.email, this.showTurnstile = true});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>(); // For validation
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _streetController = TextEditingController();
  final _cityController = TextEditingController();
  final _stateController = TextEditingController();
  final _countryController = TextEditingController();
  final _postalCodeController = TextEditingController();
  bool _emailNotifications = true; // Default prefs
  bool _smsNotifications = false;
  bool _isLoading = false; // For spinner
  bool _termsAccepted = false;
  String? _turnstileToken;
  late final TapGestureRecognizer _termsTap;

  bool get _hasTurnstileToken =>
      _turnstileToken != null && _turnstileToken!.isNotEmpty;

  bool get _canCreateAccount =>
      !_isLoading &&
      _termsAccepted &&
      (!widget.showTurnstile || _hasTurnstileToken);

  String get _turnstileBaseUrl => resolveTurnstileBaseUrl(
        web: kIsWeb,
        apiBase: backendBaseUrl,
        webOrigin: Uri.base.origin,
      );

  @override
  void initState() {
    super.initState();
    _termsTap = TapGestureRecognizer()..onTap = _openTerms;
    final fromLink = widget.email ?? Uri.base.queryParameters['email'];
    if (fromLink != null && fromLink.trim().isNotEmpty) {
      _emailController.text = fromLink.trim();
    }
  }

  @override
  void dispose() {
    _termsTap.dispose();
    // Clean up controllers
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _streetController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _countryController.dispose();
    _postalCodeController.dispose();
    super.dispose();
  }

  String _signupErrorText(Object error) {
    final text = error.toString();
    const prefix = 'Exception: ';
    if (text.startsWith(prefix)) return text.substring(prefix.length);
    return text;
  }

  Future<void> _openTerms() async {
    final opened = await launchUrl(
      termsDocumentUri(),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the Terms and Privacy Policy'),
        ),
      );
    }
  }

  void _setTurnstileToken(String? token) {
    final next = token != null && token.isNotEmpty ? token : null;
    if (next == _turnstileToken) return;
    setState(() => _turnstileToken = next);
  }

  Future<void> _signup() async {
    final token = _turnstileToken;
    if (widget.showTurnstile && (token == null || token.isEmpty)) {
      setState(() => _turnstileToken = null);
      return;
    }
    if (_formKey.currentState!.validate()) {
      setState(() => _isLoading = true);
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      try {
        await userProvider.signup(
          // Call new signup method (add to UserProvider below)
          _firstNameController.text,
          _lastNameController.text,
          _emailController.text,
          _passwordController.text,
          _phoneController.text,
          {
            'street': _streetController.text,
            'city': _cityController.text,
            'state': _stateController.text,
            'country': _countryController.text,
            'postalCode': _postalCodeController.text,
          },
          {'email': _emailNotifications, 'sms': _smsNotifications},
          turnstileToken: token ?? '',
          termsAccepted: _termsAccepted,
        );
        if (!mounted) return;
        if (userProvider.token == null || userProvider.token!.isEmpty) {
          navigator.pushReplacement(
            MaterialPageRoute(builder: (context) => const LoginScreen()),
          );
          return;
        }
        await continueAfterAuth(context);
      } catch (e) {
        if (!mounted) return;
        messenger.showSnackBar(SnackBar(content: Text(_signupErrorText(e))));
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sign Up for PlanItVibe'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const LoginScreen()),
              );
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            child: const Text('Have an account? Log in'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.person_add,
                size: 80,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 32),
              // Basic Info
              TextFormField(
                controller: _firstNameController,
                decoration: const InputDecoration(
                  labelText: 'First Name',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person),
                ),
                validator: (value) =>
                    value?.isEmpty ?? true ? 'First name required' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _lastNameController,
                decoration: const InputDecoration(
                  labelText: 'Last Name',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: (value) =>
                    value?.isEmpty ?? true ? 'Last name required' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.email),
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  if (value == null || value.isEmpty) return 'Email required';
                  if (!RegExp(
                    r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$',
                  ).hasMatch(value)) {
                    return 'Invalid email';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passwordController,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.lock),
                ),
                obscureText: true,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Password required';
                  }
                  if (value.length < 6) {
                    return 'Password must be at least 6 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _phoneController,
                decoration: const InputDecoration(
                  labelText: 'Phone Number',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.phone),
                ),
                keyboardType: TextInputType.phone,
                validator: (value) =>
                    value?.isEmpty ?? true ? 'Phone required' : null,
              ),
              const SizedBox(height: 24),

              // Address Section
              const Text(
                'Address',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _streetController,
                decoration: const InputDecoration(
                  labelText: 'Street',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _cityController,
                      decoration: const InputDecoration(
                        labelText: 'City',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _stateController,
                      decoration: const InputDecoration(
                        labelText: 'State',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _countryController,
                      decoration: const InputDecoration(
                        labelText: 'Country',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextFormField(
                      controller: _postalCodeController,
                      decoration: const InputDecoration(
                        labelText: 'Postal Code',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Notification Preferences
              const Text(
                'Notifications',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                title: const Text('Email Notifications'),
                value: _emailNotifications,
                onChanged: (value) =>
                    setState(() => _emailNotifications = value),
              ),
              SwitchListTile(
                title: const Text('SMS Notifications'),
                value: _smsNotifications,
                onChanged: (value) => setState(() => _smsNotifications = value),
              ),
              const SizedBox(height: 24),

              if (widget.showTurnstile && turnstileSiteKey.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 300,
                    height: 70,
                    child: CloudflareTurnstile(
                      siteKey: turnstileSiteKey,
                      baseUrl: _turnstileBaseUrl,
                      options: TurnstileOptions(
                        size: TurnstileSize.normal,
                        theme: TurnstileTheme.auto,
                        retryAutomatically: false,
                      ),
                      onTokenReceived: _setTurnstileToken,
                      onTokenExpired: () => _setTurnstileToken(null),
                      onError: (_) => _setTurnstileToken(null),
                    ),
                  ),
                ),
              if (widget.showTurnstile && !_hasTurnstileToken)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Text(
                    'Please complete the check',
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    key: const ValueKey('signup-terms'),
                    value: _termsAccepted,
                    onChanged: (value) =>
                        setState(() => _termsAccepted = value ?? false),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          children: [
                            const TextSpan(text: 'I agree to the '),
                            TextSpan(
                              text: 'Terms and Privacy Policy',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                decoration: TextDecoration.underline,
                              ),
                              recognizer: _termsTap,
                            ),
                            const TextSpan(
                              text:
                                  '. I understand this is a beta test and features may change.',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Sign Up Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _canCreateAccount ? _signup : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Theme.of(context).colorScheme.onPrimary,
                            ),
                          ),
                        )
                      : const Text('Sign Up', style: TextStyle(fontSize: 18)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
