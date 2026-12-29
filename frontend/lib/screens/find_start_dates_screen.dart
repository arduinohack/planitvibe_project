import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api/google_calendar.dart';
import '../models/plan.dart';
import '../providers/user_provider.dart';
import '../utils/google_calendar_copy.dart';
import '../widgets/google_calendar_privacy.dart';
import '../widgets/logout_action.dart';

class FindStartDatesScreen extends StatefulWidget {
  const FindStartDatesScreen({super.key, required this.plan});

  final Plan plan;

  @override
  State<FindStartDatesScreen> createState() => _FindStartDatesScreenState();
}

class _FindStartDatesScreenState extends State<FindStartDatesScreen> {
  late DateTime _start;
  late DateTime _end;
  TimeOfDay? _windowStart;
  TimeOfDay? _windowEnd;
  String _granularity = 'day';
  bool _loading = false;
  String? _error;
  FreeBusyResult? _result;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _start = DateTime(now.year, now.month, now.day);
    _end = _start.add(const Duration(days: 13));
  }

  String _dateStamp(DateTime value) => DateFormat('yyyy-MM-dd').format(value);

  String _clock(TimeOfDay value) {
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(start: _start, end: _end),
    );
    if (picked == null) return;
    setState(() {
      _start = picked.start;
      _end = picked.end;
    });
  }

  Future<void> _pickWindow({required bool start}) async {
    final initial = start
        ? (_windowStart ?? const TimeOfDay(hour: 9, minute: 0))
        : (_windowEnd ?? const TimeOfDay(hour: 17, minute: 0));
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null) return;
    setState(() {
      if (start) {
        _windowStart = picked;
      } else {
        _windowEnd = picked;
      }
    });
  }

  Future<void> _query() async {
    if ((_windowStart == null) != (_windowEnd == null)) {
      setState(() => _error = 'Set both a start and end time, or neither.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final token = context.read<UserProvider>().token;
    final result = await queryPlanFreeBusy(
      token: token,
      planId: widget.plan.id,
      startDate: _dateStamp(_start),
      endDate: _dateStamp(_end),
      windowStart: _windowStart == null ? null : _clock(_windowStart!),
      windowEnd: _windowEnd == null ? null : _clock(_windowEnd!),
      granularity: _granularity,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.status != 200) {
        _result = null;
        _error = result.error ?? 'Could not load free/busy';
      } else {
        _result = result;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(findGoodStartDatesLabel),
        actions: const [LogoutAction()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const GoogleCalendarPrivacyCopy(),
          const SizedBox(height: 8),
          const Text(planStartUnchangedCopy),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Date range'),
            subtitle: Text('${_dateStamp(_start)} to ${_dateStamp(_end)}'),
            trailing: const Icon(Icons.date_range),
            onTap: _pickRange,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Time of day (optional)'),
            subtitle: Text(
              _windowStart == null || _windowEnd == null
                  ? 'All day'
                  : '${_clock(_windowStart!)} to ${_clock(_windowEnd!)}',
            ),
            trailing: Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => _pickWindow(start: true),
                  child: const Text('Start'),
                ),
                TextButton(
                  onPressed: () => _pickWindow(start: false),
                  child: const Text('End'),
                ),
                if (_windowStart != null || _windowEnd != null)
                  TextButton(
                    onPressed: () => setState(() {
                      _windowStart = null;
                      _windowEnd = null;
                    }),
                    child: const Text('Clear'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'day', label: Text('Day by day')),
              ButtonSegment(value: 'hour', label: Text('Hour by hour')),
            ],
            selected: {_granularity},
            onSelectionChanged: (selected) {
              setState(() => _granularity = selected.first);
            },
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _loading ? null : _query,
            child: Text(_loading ? 'Checking…' : 'Check availability'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (_result != null) ...[
            const SizedBox(height: 24),
            Text(
              'Availability in ${_result!.timeZone}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            for (final day in _result!.days) _DayCard(slot: day),
            if (_result!.granularity == 'hour') ...[
              const SizedBox(height: 16),
              const Text(
                'Hour by hour',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              for (final hour in _result!.hours) _DayCard(slot: hour),
            ],
          ],
        ],
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.slot});

  final FreeBusySlot slot;

  String _names(List<FreeBusyPerson> people) {
    if (people.isEmpty) return 'None';
    return people.map((person) => person.name).join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final heading = slot.start == null
        ? slot.date
        : '${slot.date} ${slot.start}–${slot.end}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(heading, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('Free: ${_names(slot.free)}'),
            Text('Busy: ${_names(slot.busy)}'),
            for (final person in slot.busy)
              for (final block in person.blocks)
                Text(
                  '${person.name}: ${block.start} – ${block.end}',
                  style: const TextStyle(fontSize: 13),
                ),
            Text('Not connected: ${_names(slot.notConnected)}'),
          ],
        ),
      ),
    );
  }
}
