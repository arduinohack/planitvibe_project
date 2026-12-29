import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api/google_calendar.dart';
import '../config/config.dart';
import '../utils/directions_window.dart';
import '../utils/google_calendar_copy.dart';
import '../utils/logger.dart';
import '../providers/user_provider.dart'; // For update
import '../models/user.dart'; // User model with Address/Preferences
import '../utils/boat_navigation.dart';
import '../widgets/google_calendar_privacy.dart';
import '../widgets/header_stencil.dart';
import '../widgets/logout_action.dart';

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>(); // For validation
  late User _currentUser; // Track edited user
  late TextEditingController _firstNameController;
  late TextEditingController _lastNameController;
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  late TextEditingController _streetController;
  late TextEditingController _cityController;
  late TextEditingController _stateController;
  late TextEditingController _countryController;
  late TextEditingController _postalCodeController;
  bool _emailNotifications = true; // For preferences
  bool _smsNotifications = false;
  String _temperatureUnit = 'f';
  String _timeFormat = '12';
  String _boatNavigation = boatNavigationDefault;
  late TextEditingController _directionsBufferController;
  late TextEditingController _postVisitController;
  int _savedBufferHours = AppConfig.defaultDirectionsBufferHours;
  int _savedPostVisitHours = defaultDirectionsPostVisitHours;
  bool _bufferReady = false;
  bool _isSaving = false;
  bool _hasChanges = false;
  bool _calendarConnected = false;
  bool _calendarBusy = false;
  String? _calendarError;

  @override
  void initState() {
    super.initState();
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    _currentUser =
        userProvider.currentUser ??
        User(
          // Load from provider, fallback to stub
          id: 'user123',
          firstName: 'Alex',
          lastName: 'Vander',
          email: 'alex@vandervibe.com',
          phoneNumber: '+1-555-1234',
          address: Address(
            street: '123 Wander St',
            city: 'New York',
            state: 'NY',
            country: 'USA',
            postalCode: '10001',
          ),
          notificationPreferences: NotificationPreferences(
            email: true,
            sms: false,
          ),
          createdAt: DateTime.now(),
        );
    _emailNotifications = _currentUser.notificationPreferences.email;
    _smsNotifications = _currentUser.notificationPreferences.sms;
    _temperatureUnit = _currentUser.temperatureUnit;
    _timeFormat = _currentUser.timeFormat;
    _boatNavigation = boatNavigationValue(_currentUser.boatNavigation);
    _savedBufferHours = _currentUser.directionsPreVisitHours;
    _directionsBufferController = TextEditingController(
      text: '$_savedBufferHours',
    );
    _savedPostVisitHours = _currentUser.directionsPostVisitHours;
    _postVisitController = TextEditingController(
      text: '$_savedPostVisitHours',
    );
    WidgetsBinding.instance.addObserver(this);
    _loadDirectionsBuffer();
    _loadCalendarStatus();
    // Set controllers from _currentUser
    _firstNameController = TextEditingController(text: _currentUser.firstName);
    _lastNameController = TextEditingController(text: _currentUser.lastName);
    _emailController = TextEditingController(text: _currentUser.email);
    _phoneController = TextEditingController(text: _currentUser.phoneNumber);
    _streetController = TextEditingController(
      text: _currentUser.address.street,
    );
    _cityController = TextEditingController(text: _currentUser.address.city);
    _stateController = TextEditingController(text: _currentUser.address.state);
    _countryController = TextEditingController(
      text: _currentUser.address.country,
    );
    _postalCodeController = TextEditingController(
      text: _currentUser.address.postalCode,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadCalendarStatus();
    }
  }

  Future<void> _loadCalendarStatus() async {
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final status = await fetchGoogleCalendarStatus(token);
    if (!mounted) return;
    setState(() {
      _calendarConnected = status.connected;
      _calendarError = status.status == 200 ? null : status.error;
    });
  }

  Future<void> _connectCalendar() async {
    setState(() {
      _calendarBusy = true;
      _calendarError = null;
    });
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final started = await startGoogleCalendarConnect(token);
    if (!mounted) return;
    if (started.status != 200 || started.url == null) {
      setState(() {
        _calendarBusy = false;
        _calendarError = started.error ?? 'Could not start Google Calendar';
      });
      return;
    }
    final opened = await launchUrl(
      Uri.parse(started.url!),
      mode: LaunchMode.externalApplication,
    );
    if (!mounted) return;
    setState(() => _calendarBusy = false);
    if (!opened) {
      setState(() => _calendarError = 'Could not open Google Calendar');
      return;
    }
    await _loadCalendarStatus();
  }

  Future<void> _disconnectCalendar() async {
    setState(() {
      _calendarBusy = true;
      _calendarError = null;
    });
    final token = Provider.of<UserProvider>(context, listen: false).token;
    final result = await disconnectGoogleCalendar(token);
    if (!mounted) return;
    setState(() {
      _calendarBusy = false;
      _calendarConnected = result.connected;
      _calendarError = result.status == 200
          ? null
          : (result.error ?? 'Could not disconnect Google Calendar');
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Clean up controllers
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _streetController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _countryController.dispose();
    _postalCodeController.dispose();
    _directionsBufferController.dispose();
    _postVisitController.dispose();
    super.dispose();
  }

  Future<void> _loadDirectionsBuffer() async {
    final stored = await AppConfig.storedDirectionsBufferHours(_currentUser.id);
    if (!mounted) return;
    final hours = stored ?? _currentUser.directionsPreVisitHours;
    final untouched =
        _directionsBufferController.text.trim() == '$_savedBufferHours';
    setState(() {
      _savedBufferHours = hours;
      _bufferReady = true;
      if (untouched) _directionsBufferController.text = '$hours';
    });
  }

  Widget _hoursField({
    required TextEditingController controller,
    required String label,
    required int savedHours,
  }) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      validator: (value) {
        final hours = int.tryParse((value ?? '').trim());
        if (hours == null) return 'Enter a whole number of hours';
        return null;
      },
      onChanged: (value) {
        final hours = int.tryParse(value.trim());
        if (hours != null && hours != savedHours) {
          setState(() => _hasChanges = true);
        }
      },
    );
  }

  int? _enteredBufferHours() {
    return int.tryParse(_directionsBufferController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Added: Intercept back gesture
      canPop: false, // Prevent pop until we handle it
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return; // Already popped (e.g., from dialog button)
        if (!_hasChanges) {
          Navigator.pop(context); // No changes: Allow back
          return;
        }
        final navigator = Navigator.of(context);
        // Changes made: Show warning dialog
        final shouldSave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Unsaved Changes'),
            content: const Text(
              'You have unsaved changes. Save before leaving?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false), // Discard
                child: const Text('Discard'),
              ),
              TextButton(
                onPressed: () async {
                  final dialogNavigator = Navigator.of(context);
                  await _saveProfile();
                  dialogNavigator.pop(true);
                },
                child: const Text('Save and Return'),
              ),
            ],
          ),
        );
        if (shouldSave == false) {
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('User Profile'),
          actions: [
            IconButton(
              icon: Icon(_isSaving ? Icons.hourglass_empty : Icons.save),
              onPressed: (_hasChanges && !_isSaving)
                  ? _saveProfile
                  : null, // Disable until changes
              tooltip: 'Save Profile',
            ),
            const LogoutAction(),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const HeaderStencilSection(),
                const SizedBox(height: 24),
                // Basic Info Section
                const Text(
                  'Basic Info',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _firstNameController,
                  decoration: const InputDecoration(
                    labelText: 'First Name',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                      value?.isEmpty ?? true ? 'First name required' : null,
                  onChanged: (value) {
                    logger.i(
                      'FirstName changed: "$value" (different from original: ${value != _currentUser.firstName})',
                    );
                    if (value != _currentUser.firstName) {
                      setState(() => _hasChanges = true); // Detect change
                    }
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _lastNameController,
                  decoration: const InputDecoration(
                    labelText: 'Last Name',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                      value?.isEmpty ?? true ? 'Last name required' : null,
                  onChanged: (value) {
                    if (value != _currentUser.lastName) {
                      setState(() => _hasChanges = true); // Detect change
                    }
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailController,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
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
                  controller: _phoneController,
                  decoration: const InputDecoration(
                    labelText: 'Phone Number',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.phone,
                  validator: (value) =>
                      value?.isEmpty ?? true ? 'Phone required' : null,
                  onChanged: (value) {
                    if (value != _currentUser.phoneNumber) {
                      setState(() => _hasChanges = true); // Detect change
                    }
                  },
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
                  onChanged: (value) {
                    if (value != _currentUser.address.street) {
                      setState(() => _hasChanges = true);
                    }
                  },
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
                        onChanged: (value) {
                          if (value != _currentUser.address.city) {
                            setState(() => _hasChanges = true);
                          }
                        },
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
                        onChanged: (value) {
                          if (value != _currentUser.address.state) {
                            setState(() => _hasChanges = true);
                          }
                        },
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
                        onChanged: (value) {
                          if (value != _currentUser.address.country) {
                            setState(() => _hasChanges = true);
                          }
                        },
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
                        onChanged: (value) {
                          if (value != _currentUser.address.postalCode) {
                            setState(() => _hasChanges = true);
                          }
                        },
                        keyboardType: TextInputType.number,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // Notification Preferences Section
                const Text(
                  'Notifications',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('Email Notifications'),
                  value: _emailNotifications,
                  onChanged: (value) {
                    setState(() => _emailNotifications = value);
                    if (value != _currentUser.notificationPreferences.email) {
                      setState(() => _hasChanges = true); // Detect change
                    }
                  },
                ),
                SwitchListTile(
                  title: const Text('SMS Notifications'),
                  value: _smsNotifications,
                  onChanged: (value) {
                    setState(() => _smsNotifications = value);
                    if (value != _currentUser.notificationPreferences.sms) {
                      setState(() => _hasChanges = true); // Detect change
                    }
                  },
                ),
                const SizedBox(height: 24),
                const Text(
                  'Weather',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text('Temperature'),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'f', label: Text('Fahrenheit')),
                    ButtonSegment(value: 'c', label: Text('Celsius')),
                  ],
                  selected: {_temperatureUnit},
                  onSelectionChanged: (selected) {
                    final value = selected.first;
                    setState(() => _temperatureUnit = value);
                    if (value != _currentUser.temperatureUnit) {
                      setState(() => _hasChanges = true);
                    }
                  },
                ),
                const SizedBox(height: 24),
                const Text(
                  'Time',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text('Clock on new plans and outside a plan'),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: '12', label: Text('12-hour')),
                    ButtonSegment(value: '24', label: Text('24-hour')),
                  ],
                  selected: {_timeFormat},
                  onSelectionChanged: (selected) {
                    final value = selected.first;
                    setState(() => _timeFormat = value);
                    if (value != _currentUser.timeFormat) {
                      setState(() => _hasChanges = true);
                    }
                  },
                ),
                const SizedBox(height: 24),
                const Text(
                  'Directions',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text('Boat navigation'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _boatNavigation,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    helperText: 'Chart opened from a Boating activity',
                  ),
                  items: [
                    for (final choice in boatNavigationChoices)
                      DropdownMenuItem(
                        value: choice,
                        child: Text(boatNavigationLabel(choice)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _boatNavigation = value);
                    if (value != _currentUser.boatNavigation) {
                      setState(() => _hasChanges = true);
                    }
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _hoursField(
                        controller: _directionsBufferController,
                        label: 'Hours before',
                        savedHours: _savedBufferHours,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _hoursField(
                        controller: _postVisitController,
                        label: 'Hours after',
                        savedHours: _savedPostVisitHours,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const Text(
                  'Google Calendar',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const GoogleCalendarPrivacyCopy(),
                const SizedBox(height: 8),
                Text(
                  _calendarConnected
                      ? 'Google Calendar is connected.'
                      : 'Google Calendar is not connected.',
                ),
                if (_calendarError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _calendarError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                if (_calendarConnected)
                  OutlinedButton(
                    onPressed: _calendarBusy ? null : _disconnectCalendar,
                    child: const Text(googleCalendarDisconnectLabel),
                  )
                else
                  FilledButton(
                    onPressed: _calendarBusy ? null : _connectCalendar,
                    child: const Text(googleCalendarConnectLabel),
                  ),
                TextButton(
                  onPressed: _calendarBusy ? null : _loadCalendarStatus,
                  child: const Text('Refresh calendar status'),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Save the profile (async for API call)
  Future<void> _saveProfile() async {
    // Already async from earlier
    if (_formKey.currentState!.validate()) {
      setState(() => _isSaving = true);
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      final updates = <String, dynamic>{}; // Start with empty map

      // Add basic fields if changed
      if (_firstNameController.text.isNotEmpty) {
        updates['firstName'] = _firstNameController.text;
      }
      if (_lastNameController.text.isNotEmpty) {
        updates['lastName'] = _lastNameController.text;
      }

      // Add phone if changed or not empty
      if (_phoneController.text.isNotEmpty &&
          _phoneController.text != _currentUser.phoneNumber) {
        updates['phoneNumber'] = _phoneController.text;
      }

      // Add address if any field changed
      final newAddress = Address(
        street: _streetController.text,
        city: _cityController.text,
        state: _stateController.text,
        country: _countryController.text,
        postalCode: _postalCodeController.text,
      );
      if (newAddress != _currentUser.address) {
        updates['address'] = newAddress.toJson();
      }
      // Prefs
      final newPrefs = NotificationPreferences(
        email: _emailNotifications,
        sms: _smsNotifications,
      );
      if (newPrefs != _currentUser.notificationPreferences) {
        updates['notificationPreferences'] = newPrefs
            .toJson(); // Always add notification preferences (they're toggles)
      }
      if (_temperatureUnit != _currentUser.temperatureUnit) {
        updates['temperatureUnit'] = _temperatureUnit;
      }
      if (_timeFormat != _currentUser.timeFormat) {
        updates['timeFormat'] = _timeFormat;
      }
      if (_boatNavigation != _currentUser.boatNavigation) {
        updates['boatNavigation'] = _boatNavigation;
      }
      final preVisitHours = _enteredBufferHours();
      if (_bufferReady &&
          preVisitHours != null &&
          preVisitHours != _savedBufferHours) {
        updates['directionsPreVisitHours'] = preVisitHours;
        await AppConfig.setDirectionsBufferHours(
          _currentUser.id,
          preVisitHours,
        );
        _savedBufferHours = preVisitHours;
      }
      final postVisitHours = int.tryParse(_postVisitController.text.trim());
      if (postVisitHours != null && postVisitHours != _savedPostVisitHours) {
        updates['directionsPostVisitHours'] = postVisitHours;
      }
      if (updates.isEmpty) {
        if (mounted) {
          setState(() {
            _isSaving = false;
            _hasChanges = false;
          });
        }
        return;
      }
      try {
        logger.i('Updating User');
        await userProvider.updateUser(updates);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Profile saved!')));
          Navigator.pop(context);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Save error: $e')));
        }
      } finally {
        setState(() => _isSaving = false);
      }
    }
  }
}
