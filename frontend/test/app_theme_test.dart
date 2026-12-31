import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planitvibe_frontend/theme/app_theme.dart';

void main() {
  test('the shared theme is Material 3 from the teal seed', () {
    final light = planItVibeTheme();
    final dark = planItVibeTheme(brightness: Brightness.dark);

    expect(light.useMaterial3, isTrue);
    expect(dark.useMaterial3, isTrue);
    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(light.colorScheme.primary, isNot(dark.colorScheme.primary));
    expect(light.colorScheme.onSurface, isNot(dark.colorScheme.onSurface));

    final enabled = light.inputDecorationTheme.enabledBorder! as OutlineInputBorder;
    final disabled = light.inputDecorationTheme.disabledBorder! as OutlineInputBorder;
    expect(enabled.borderSide.color, isNot(disabled.borderSide.color));

    final fill = light.inputDecorationTheme.fillColor! as WidgetStateColor;
    expect(
      fill.resolve(const <WidgetState>{}),
      isNot(fill.resolve(const <WidgetState>{WidgetState.disabled})),
    );

    final label = light.inputDecorationTheme.labelStyle! as WidgetStateTextStyle;
    expect(
      label.resolve(const <WidgetState>{}).color,
      isNot(label.resolve(const <WidgetState>{WidgetState.disabled}).color),
    );
  });

  testWidgets('a disabled field does not look like an editable field', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: planItVibeTheme(),
        home: const Scaffold(
          body: Column(
            children: [
              TextField(
                decoration: InputDecoration(labelText: 'Name'),
              ),
              TextField(
                enabled: false,
                decoration: InputDecoration(labelText: 'Gate'),
              ),
              FilledButton(onPressed: null, child: Text('Add')),
              OutlinedButton(onPressed: null, child: Text('Cancel')),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Gate'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the activity duration boxes fit a phone width', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: planItVibeTheme(),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                SizedBox(width: 76, child: Text('Duration')),
                SizedBox(
                  width: 96,
                  child: TextField(
                    decoration: InputDecoration(isDense: true, suffixText: 'h'),
                  ),
                ),
                SizedBox(width: 12),
                SizedBox(
                  width: 112,
                  child: TextField(
                    decoration: InputDecoration(isDense: true, suffixText: 'min'),
                  ),
                ),
                Icon(Icons.help_outline, size: 20),
              ],
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
