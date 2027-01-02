import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'biometric_unlock.dart';
import 'providers/user_provider.dart';
import 'providers/invitation_provider.dart';
import 'providers/plan_provider.dart';
import 'screens/cold_start_gate.dart';
import 'screens/login_screen.dart'; // Login if no token
import 'screens/signup_screen.dart';
import 'screens/verify_email_screen.dart';
import 'session_resume.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
//import 'screens/home_screen.dart'; // Home if logged in

final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// The page a fresh browser URL should open. Flutter web keeps the app route
/// in the hash, so an email link to /signup would otherwise show login.
Widget authHomeFor(Uri uri) {
  if (isVerifyEmailLocation(uri)) {
    return VerifyEmailScreen(token: uri.queryParameters['token']);
  }
  if (isSignupLocation(uri)) {
    return SignupScreen(email: uri.queryParameters['email']);
  }
  if (mobileBiometricPlatform) return const ColdStartGate();
  return const LoginScreen();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final themeController = ThemeController();
  await themeController.load();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: themeController),
        ChangeNotifierProvider(
          create: (context) {
            final user = UserProvider();
            // Mobile waits until the activity can show the system prompt.
            if (!mobileBiometricPlatform) user.loadStoredToken();
            return user;
          },
        ),
        ChangeNotifierProvider(create: (_) => InvitationProvider()),
        ChangeNotifierProvider(create: (_) => PlanProvider()),
      ],
      child: MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeMode = context.watch<ThemeController>().materialThemeMode;
    return MaterialApp(
      navigatorKey: _rootNavigatorKey,
      title: 'PlanItVibe',
      builder: (context, child) {
        return SessionResume(
          navigatorKey: _rootNavigatorKey,
          child: child ?? const SizedBox.shrink(),
        );
      },
      theme: planItVibeTheme(),
      darkTheme: planItVibeTheme(brightness: Brightness.dark),
      themeMode: themeMode,
      home: authHomeFor(Uri.base),
      routes: {
        '/signup': (context) {
          final email = Uri.base.queryParameters['email'];
          return SignupScreen(email: email);
        },
        '/verify-email': (context) {
          return VerifyEmailScreen(token: Uri.base.queryParameters['token']);
        },
      },
    );
  }
}
