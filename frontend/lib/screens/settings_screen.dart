import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/config.dart'; // For AppConfig
import '../theme/theme_controller.dart';
import '../widgets/logout_action.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _timeoutSeconds = 30;
  int _defaultDuration = 60;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    _timeoutSeconds = await AppConfig.timeoutSeconds;
    _defaultDuration = await AppConfig.defaultDurationMinutes;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: const [LogoutAction()],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Theme',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text('Follow the device, or keep light or dark.'),
            const SizedBox(height: 8),
            Consumer<ThemeController>(
              builder: (context, theme, child) {
                return SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                  ],
                  selected: {theme.mode},
                  onSelectionChanged: (selected) {
                    theme.setMode(selected.first);
                  },
                );
              },
            ),
            const SizedBox(height: 24),
            // Timeout slider
            Row(
              children: [
                const Text('Network Timeout (seconds):'),
                Expanded(
                  child: Slider(
                    value: _timeoutSeconds.toDouble(),
                    min: 10.0,
                    max: 120.0,
                    divisions: 11,
                    onChanged: (value) async {
                      final newValue = value.round();
                      setState(() => _timeoutSeconds = newValue);
                      await AppConfig.setTimeoutSeconds(newValue);
                    },
                  ),
                ),
                Text('$_timeoutSeconds'),
              ],
            ),
            const SizedBox(height: 16),
            // Duration slider
            Row(
              children: [
                const Text('Default Activity Duration (minutes):'),
                Expanded(
                  child: Slider(
                    value: _defaultDuration.toDouble(),
                    min: 30.0,
                    max: 480.0,
                    divisions: 15,
                    onChanged: (value) async {
                      final newValue = value.round();
                      setState(() => _defaultDuration = newValue);
                      await AppConfig.setDefaultDurationMinutes(newValue);
                    },
                  ),
                ),
                Text('$_defaultDuration'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
