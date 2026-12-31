import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../biometric_unlock.dart';
import '../providers/user_provider.dart'; // For login
import 'auth_landing.dart';
import 'signup_screen.dart'; // For sign up navigation
import 'forgot_password_screen.dart'; // For forgot password navigation

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>(); // For validation
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false; // For loading spinner
  bool _showPassword = false;
  UserProvider? _user;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _user = Provider.of<UserProvider>(context, listen: false);
      _user!.addListener(_onUser);
      _onUser();
    });
  }

  void _onUser() {
    if (!mounted) return;
    final user = _user;
    if (user == null || !user.consumeBiometricEntry()) return;
    continueAfterAuth(context);
  }

  @override
  void dispose() {
    _user?.removeListener(_onUser);
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final form = _formKey.currentState;
    if (form == null) {
      _showError('form was null');
      return;
    }
    if (!form.validate()) return;
    setState(() => _isLoading = true);
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    try {
      final failure = await userProvider.login(
        _emailController.text,
        _passwordController.text,
      );
      if (!mounted) return;
      if (failure != null) {
        _showError(failure);
        return;
      }
      if (userProvider.token == null) {
        _showError('token was null');
        return;
      }
      await offerBiometricUnlock(context);
      if (!mounted) return;
      await continueAfterAuth(context);
    } catch (e) {
      if (!mounted) return;
      _showError(_loginErrorText(e));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  String _loginErrorText(Object error) {
    final text = error.toString();
    const prefix = 'Exception: ';
    if (text.startsWith(prefix)) return text.substring(prefix.length);
    return text;
  }

  // Helper: Compute onPressed based on fields (enable/disable logic)
  VoidCallback? _getOnPressed() {
    final emailValid = _emailController.text.trim().isNotEmpty;
    final passwordValid = _passwordController.text.trim().isNotEmpty;
    final condition = emailValid && passwordValid && !_isLoading;
    //print(
    //  'Condition: $condition (email: $emailValid, password: $passwordValid, loading: $_isLoading)',
    //); // Debug optional
    return condition ? _login : null; // Return _login if true, null if false
  }

  void _submitFromField(String _) {
    final submit = _getOnPressed();
    if (submit == null) return;
    submit();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login to PlanItVibe')),
      body: Builder(
        builder: (context) {
          return Padding(
            padding: const EdgeInsets.all(16.0),
            child: Align(
              alignment: Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Image.asset('assets/planitvibe_logo.png', width: 96),
                      const SizedBox(height: 16),
                      const Text(
                        'PlanItVibe',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 32),
                      TextFormField(
                        controller: _emailController,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.email),
                        ),
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: _submitFromField,
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Email required';
                          }
                          if (!RegExp(
                            r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$',
                          ).hasMatch(value)) {
                            return 'Invalid email';
                          }
                          return null;
                        },
                        onChanged: (value) {
                          setState(() {}); // Rebuild to re-check condition
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _passwordController,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.lock),
                          suffixIcon: IconButton(
                            tooltip: _showPassword
                                ? 'Hide password'
                                : 'Show password',
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                            onPressed: () {
                              setState(() => _showPassword = !_showPassword);
                            },
                          ),
                        ),
                        obscureText: !_showPassword,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: _submitFromField,
                        validator: (value) {
                          final trimmedValue = value?.trim();
                          if (trimmedValue == null || trimmedValue.isEmpty) {
                            return 'Password required';
                          }
                          if (trimmedValue.length < 6) {
                            return 'Password must be at least 6 characters';
                          }
                          return null;
                        },
                        onChanged: (value) {
                          setState(() {}); // Rebuild to re-check condition
                        },
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed:
                              _getOnPressed(), // Fixed: Calls the helper (evaluates condition outside)
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.primary,
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.onPrimary,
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
                              : const Text(
                                  'Login',
                                  style: TextStyle(fontSize: 18),
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextButton(
                        // Added: Sign Up link
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const SignupScreen(),
                            ),
                          );
                        },
                        child: const Text('Don\'t have an account? Sign up'),
                      ),
                      const SizedBox(height: 16),
                      TextButton(
                        // Added: Forgot Password link
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  const ForgotPasswordScreen(),
                            ),
                          );
                        },
                        child: const Text('Forgot password'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
