import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:planitvibe_frontend/main.dart';
import 'package:planitvibe_frontend/providers/invitation_provider.dart';
import 'package:planitvibe_frontend/providers/plan_provider.dart';
import 'package:planitvibe_frontend/providers/user_provider.dart';
import 'package:planitvibe_frontend/screens/login_screen.dart';
import 'package:planitvibe_frontend/screens/settings_screen.dart';
import 'package:planitvibe_frontend/theme/app_theme.dart';
import 'package:planitvibe_frontend/theme/theme_controller.dart';

Future<void> _pumpApp(WidgetTester tester, ThemeController theme) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeController>.value(value: theme),
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider(create: (_) => InvitationProvider()),
        ChangeNotifierProvider(create: (_) => PlanProvider()),
      ],
      child: const MyApp(),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('a missing or unknown theme choice is system', () {
    expect(themeModeFromStored(null), ThemeMode.system);
    expect(themeModeFromStored(''), ThemeMode.system);
    expect(themeModeFromStored('sepia'), ThemeMode.system);
    expect(themeModeFromStored('light'), ThemeMode.light);
    expect(themeModeFromStored('dark'), ThemeMode.dark);
    expect(themeModeToStored(ThemeMode.system), 'system');
    expect(themeModeToStored(ThemeMode.light), 'light');
    expect(themeModeToStored(ThemeMode.dark), 'dark');
  });

  test('the theme choice is remembered', () async {
    final theme = ThemeController();
    await theme.load();
    expect(theme.mode, ThemeMode.system);

    await theme.setMode(ThemeMode.dark);
    final again = ThemeController();
    await again.load();
    expect(again.mode, ThemeMode.dark);
  });

  testWidgets('the default theme mode is system and login follows it', (
    tester,
  ) async {
    final theme = ThemeController();
    await theme.load();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await _pumpApp(tester, theme);

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);
    expect(app.theme, isNotNull);
    expect(app.darkTheme, isNotNull);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(LoginScreen))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('changing the theme choice updates the app without a restart', (
    tester,
  ) async {
    final theme = ThemeController();
    await theme.load();
    await _pumpApp(tester, theme);

    await theme.setMode(ThemeMode.dark);
    await tester.pump();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect(
      Theme.of(tester.element(find.byType(LoginScreen))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('settings offers System, Light, and Dark', (tester) async {
    final theme = ThemeController();
    await theme.load();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeController>.value(value: theme),
          ChangeNotifierProvider(create: (_) => UserProvider()),
          ChangeNotifierProvider(create: (_) => InvitationProvider()),
          ChangeNotifierProvider(create: (_) => PlanProvider()),
        ],
        child: MaterialApp(
          theme: planItVibeTheme(),
          darkTheme: planItVibeTheme(brightness: Brightness.dark),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('System'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pump();
    expect(theme.mode, ThemeMode.dark);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(themeModePreferenceKey), 'dark');
  });
}
