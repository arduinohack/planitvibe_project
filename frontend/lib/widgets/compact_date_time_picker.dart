import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Builds controls above the calendar, such as the start-time shortcuts.
typedef CompactDateTimeHeader =
    Widget Function(DateTime value, ValueChanged<DateTime> replace);

const _sideBySideWidth = 760.0;

/// Calendar, gap, and a clock wide enough for the hour and AM/PM on one line.
const _sideBySideSlot = 340.0 + 12.0 + 320.0;

DateTime _clampWall(DateTime value) {
  final first = DateTime(2000);
  final last = DateTime(2100);
  final date = DateTime(value.year, value.month, value.day);
  final clamped = date.isBefore(first)
      ? first
      : date.isAfter(last)
      ? last
      : date;
  return DateTime(
    clamped.year,
    clamped.month,
    clamped.day,
    value.hour,
    value.minute,
  );
}

String _hourLabel(int hour) {
  final shown = hour % 12;
  return shown == 0 ? '12' : '$shown';
}

String _minuteLabel(int minute) => minute.toString().padLeft(2, '0');

/// Calendar and clock for one wall-clock date and time.
/// Wide space puts them side by side. Narrow space stacks the calendar
/// above the clock.
class CompactDateTimePicker extends StatelessWidget {
  final DateTime date;
  final int hour;
  final int minute;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<int> onHour;
  final ValueChanged<int> onMinute;

  const CompactDateTimePicker({
    super.key,
    required this.date,
    required this.hour,
    required this.minute,
    required this.onDate,
    required this.onHour,
    required this.onMinute,
  });

  @override
  Widget build(BuildContext context) {
    final day = DateTime(date.year, date.month, date.day);
    Widget calendar({double? width}) {
      return SizedBox(
        key: const Key('compact-calendar'),
        width: width,
        height: 400,
        child: CalendarDatePicker(
          key: ValueKey('${day.year}-${day.month}-${day.day}'),
          initialDate: day,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
          onDateChanged: onDate,
        ),
      );
    }

    final clock = _CompactClock(
      hour: hour,
      minute: minute,
      onHour: onHour,
      onMinute: onMinute,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide = constraints.maxWidth >= _sideBySideSlot;
        if (sideBySide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              calendar(width: 340),
              const SizedBox(width: 12),
              Expanded(
                child: Align(alignment: Alignment.topCenter, child: clock),
              ),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [calendar(), const SizedBox(height: 8), clock],
        );
      },
    );
  }
}

enum _DialHand { hour, minute }

class _CompactClock extends StatefulWidget {
  final int hour;
  final int minute;
  final ValueChanged<int> onHour;
  final ValueChanged<int> onMinute;

  const _CompactClock({
    required this.hour,
    required this.minute,
    required this.onHour,
    required this.onMinute,
  });

  @override
  State<_CompactClock> createState() => _CompactClockState();
}

class _CompactClockState extends State<_CompactClock> {
  _DialHand _hand = _DialHand.hour;

  void _apply(Offset local, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final delta = local - center;
    var angle = math.atan2(delta.dx, -delta.dy);
    if (angle < 0) angle += math.pi * 2;
    if (_hand == _DialHand.hour) {
      final index = (angle / (math.pi / 6)).round() % 12;
      final pm = widget.hour >= 12;
      final hour = index == 0 ? (pm ? 12 : 0) : (pm ? index + 12 : index);
      if (hour != widget.hour) widget.onHour(hour);
      return;
    }
    final minute = (angle / (math.pi / 30)).round() % 60;
    if (minute != widget.minute) widget.onMinute(minute);
  }

  void _advance() {
    if (_hand == _DialHand.hour) {
      setState(() => _hand = _DialHand.minute);
    }
  }

  void _period(bool pm) {
    final isPm = widget.hour >= 12;
    if (pm == isPm) return;
    widget.onHour((widget.hour + 12) % 24);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hourSelected = _hand == _DialHand.hour;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            _ClockPart(
              key: const Key('clock-hour'),
              label: _hourLabel(widget.hour),
              selected: hourSelected,
              onTap: () => setState(() => _hand = _DialHand.hour),
            ),
            Text(':', style: theme.textTheme.headlineSmall),
            _ClockPart(
              key: const Key('clock-minute'),
              label: _minuteLabel(widget.minute),
              selected: !hourSelected,
              onTap: () => setState(() => _hand = _DialHand.minute),
            ),
            SegmentedButton<bool>(
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment<bool>(value: false, label: Text('AM')),
                ButtonSegment<bool>(value: true, label: Text('PM')),
              ],
              selected: {widget.hour >= 12},
              onSelectionChanged: (selected) => _period(selected.first),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          key: const Key('clock-dial'),
          width: 228,
          height: 228,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) =>
                _apply(details.localPosition, const Size(228, 228)),
            onTapUp: (_) => _advance(),
            onVerticalDragDown: (details) =>
                _apply(details.localPosition, const Size(228, 228)),
            onVerticalDragUpdate: (details) =>
                _apply(details.localPosition, const Size(228, 228)),
            onVerticalDragEnd: (_) => _advance(),
            onHorizontalDragDown: (details) =>
                _apply(details.localPosition, const Size(228, 228)),
            onHorizontalDragUpdate: (details) =>
                _apply(details.localPosition, const Size(228, 228)),
            onHorizontalDragEnd: (_) => _advance(),
            child: CustomPaint(
              painter: _DialPainter(
                hours: hourSelected,
                hour: widget.hour,
                minute: widget.minute,
                face: scheme.surfaceContainerHighest,
                number: scheme.onSurface,
                hand: scheme.primary,
                onHand: scheme.onPrimary,
                textStyle:
                    theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 14),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ClockPart extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ClockPart({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            label,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: selected ? scheme.onPrimaryContainer : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  final bool hours;
  final int hour;
  final int minute;
  final Color face;
  final Color number;
  final Color hand;
  final Color onHand;
  final TextStyle textStyle;

  const _DialPainter({
    required this.hours,
    required this.hour,
    required this.minute,
    required this.face,
    required this.number,
    required this.hand,
    required this.onHand,
    required this.textStyle,
  });

  Offset _at(Offset center, double radius, double turns) {
    final angle = -math.pi / 2 + turns * math.pi * 2;
    return center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 2;
    canvas.drawCircle(center, radius, Paint()..color = face);
    final turns = hours ? (hour % 12) / 12 : minute / 60;
    final handEnd = _at(center, radius * 0.62, turns);
    canvas.drawLine(
      center,
      handEnd,
      Paint()
        ..color = hand
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(handEnd, 16, Paint()..color = hand);
    canvas.drawCircle(center, 4, Paint()..color = hand);

    if (hours) {
      for (var index = 0; index < 12; index++) {
        final label = index == 0 ? '12' : '$index';
        final selected = hour % 12 == index;
        _label(canvas, label, _at(center, radius * 0.76, index / 12), selected);
      }
      return;
    }
    for (var mark = 0; mark < 60; mark += 5) {
      final label = mark == 0 ? '00' : '$mark';
      final selected = minute == mark;
      _label(canvas, label, _at(center, radius * 0.76, mark / 60), selected);
    }
  }

  void _label(Canvas canvas, String text, Offset at, bool selected) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: textStyle.copyWith(
          color: selected ? onHand : number,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
  }

  @override
  bool shouldRepaint(_DialPainter oldDelegate) {
    return hours != oldDelegate.hours ||
        hour != oldDelegate.hour ||
        minute != oldDelegate.minute ||
        face != oldDelegate.face ||
        number != oldDelegate.number ||
        hand != oldDelegate.hand ||
        onHand != oldDelegate.onHand;
  }
}

/// Compact dialog with a calendar and a clock.
/// Wide windows show them side by side. Narrow windows stack them and scroll
/// when the screen is too short. Confirm returns the wall-clock [DateTime].
Future<DateTime?> showCompactDateTimeDialog({
  required BuildContext context,
  required String title,
  required DateTime initial,
  String Function(DateTime value)? subtitle,
  CompactDateTimeHeader? header,
}) {
  return showDialog<DateTime>(
    context: context,
    builder: (context) => _CompactDateTimeDialog(
      title: title,
      initial: initial,
      subtitle: subtitle,
      header: header,
    ),
  );
}

class _CompactDateTimeDialog extends StatefulWidget {
  final String title;
  final DateTime initial;
  final String Function(DateTime value)? subtitle;
  final CompactDateTimeHeader? header;

  const _CompactDateTimeDialog({
    required this.title,
    required this.initial,
    this.subtitle,
    this.header,
  });

  @override
  State<_CompactDateTimeDialog> createState() => _CompactDateTimeDialogState();
}

class _CompactDateTimeDialogState extends State<_CompactDateTimeDialog> {
  late DateTime _value;

  @override
  void initState() {
    super.initState();
    _value = _clampWall(widget.initial);
  }

  void _replace(DateTime next) {
    setState(() => _value = _clampWall(next));
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final wide = screen.width >= _sideBySideWidth && screen.height >= 640;
    final note = widget.subtitle?.call(_value).trim() ?? '';
    final shortcuts = widget.header?.call(_value, _replace);
    final inset = EdgeInsets.symmetric(horizontal: wide ? 16 : 8, vertical: 12);
    final maxWidth = math.max(0.0, screen.width - inset.horizontal);
    final maxHeight = math.max(0.0, screen.height - inset.vertical);
    final width = wide ? math.min(760.0, maxWidth) : math.min(420.0, maxWidth);
    final height = wide ? math.min(660.0, maxHeight) : maxHeight;
    final picker = CompactDateTimePicker(
      date: _value,
      hour: _value.hour,
      minute: _value.minute,
      onDate: (picked) {
        _replace(
          DateTime(
            picked.year,
            picked.month,
            picked.day,
            _value.hour,
            _value.minute,
          ),
        );
      },
      onHour: (hour) {
        _replace(
          DateTime(_value.year, _value.month, _value.day, hour, _value.minute),
        );
      },
      onMinute: (minute) {
        _replace(
          DateTime(_value.year, _value.month, _value.day, _value.hour, minute),
        );
      },
    );
    final details = Column(
      mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              note,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        if (shortcuts != null) ...[shortcuts, const SizedBox(height: 8)],
        if (wide) Expanded(child: picker) else picker,
      ],
    );
    return Dialog(
      insetPadding: inset,
      child: SizedBox(
        width: width,
        height: height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Expanded(
                child: wide ? details : SingleChildScrollView(child: details),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, _value),
                      child: const Text('Confirm'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
