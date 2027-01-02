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
import 'package:planitvibe_frontend/screens/signup_screen.dart';
import 'package:planitvibe_frontend/theme/app_theme.dart';
import 'package:planitvibe_frontend/theme/theme_brightness.dart';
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

  test('System follows a light or dark browser preference', () {
    expect(
      resolveThemeBrightness(
        mode: ThemeMode.system,
        platformBrightness: Brightness.dark,
        browserBrightness: Brightness.light,
      ),
      Brightness.light,
    );
    expect(
      resolveThemeBrightness(
        mode: ThemeMode.system,
        platformBrightness: Brightness.light,
        browserBrightness: Brightness.dark,
      ),
      Brightness.dark,
    );
    expect(
      resolveThemeBrightness(
        mode: ThemeMode.system,
        platformBrightness: Brightness.light,
      ),
      Brightness.light,
    );
    expect(
      resolveThemeBrightness(
        mode: ThemeMode.light,
        platformBrightness: Brightness.dark,
        browserBrightness: Brightness.dark,
      ),
      Brightness.light,
    );
    expect(
      resolveThemeBrightness(
        mode: ThemeMode.dark,
        platformBrightness: Brightness.light,
        browserBrightness: Brightness.light,
      ),
      Brightness.dark,
    );
  });

  test('web System uses the resolved browser brightness', () {
    expect(
      themeModeForMaterial(
        mode: ThemeMode.system,
        web: true,
        resolved: Brightness.light,
      ),
      ThemeMode.light,
    );
    expect(
      themeModeForMaterial(
        mode: ThemeMode.system,
        web: true,
        resolved: Brightness.dark,
      ),
      ThemeMode.dark,
    );
    expect(
      themeModeForMaterial(
        mode: ThemeMode.system,
        web: false,
        resolved: Brightness.light,
      ),
      ThemeMode.system,
    );
    expect(
      themeModeForMaterial(
        mode: ThemeMode.light,
        web: true,
        resolved: Brightness.dark,
      ),
      ThemeMode.light,
    );
    expect(pageBackgroundFor(Brightness.light), planItVibeLightPageBackground);
    expect(pageBackgroundFor(Brightness.dark), planItVibeDarkPageBackground);
    expect(pageColorSchemeFor(ThemeMode.system), 'light dark');
    expect(pageColorSchemeFor(ThemeMode.light), 'light');
    expect(pageColorSchemeFor(ThemeMode.dark), 'dark');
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

  testWidgets('System and a light platform keep login light', (tester) async {
    final theme = ThemeController();
    await theme.load();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await _pumpApp(tester, theme);

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(LoginScreen))).brightness,
      Brightness.light,
    );
  });

  testWidgets('System follows a platform brightness change without a restart', (
    tester,
  ) async {
    final theme = ThemeController();
    await theme.load();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await _pumpApp(tester, theme);
    expect(
      Theme.of(tester.element(find.byType(LoginScreen))).brightness,
      Brightness.light,
    );

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pump();
    expect(
      Theme.of(tester.element(find.byType(LoginScreen))).brightness,
      Brightness.dark,
    );

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pump();
    expect(
      Theme.of(tester.element(find.byType(LoginScreen))).brightness,
      Brightness.light,
    );
  });

  testWidgets('Light stays light and Dark stays dark', (tester) async {
    final theme = ThemeController();
    await theme.load();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await _pumpApp(tester, theme);

    await theme.setMode(ThemeMode.light);
    await tester.pump();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    expect(
      Theme.of(tester.element(find.byType(LoginScreen))).brightness,
      Brightness.light,
    );

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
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

  testWidgets('signup follows System when the platform is light', (
    tester,
  ) async {
    final theme = ThemeController();
    await theme.load();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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
          themeMode: theme.materialThemeMode,
          home: const SignupScreen(showTurnstile: false),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(SignupScreen), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(SignupScreen))).brightness,
      Brightness.light,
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
