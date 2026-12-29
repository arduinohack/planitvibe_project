import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'activity_time.dart';
import 'clock_format.dart';

/// One itinerary row already ordered for the plan screen.
class PlanPdfRow {
  final String? dayHeader;
  final String type;
  final String name;
  final String start;
  final String end;
  final String duration;
  final String location;
  final String details;
  final String bookingReference;
  final String origin;
  final String originCountry;
  final String destination;
  final String cost;
  final String gate;
  final String baggageClaim;
  final String roomNumber;
  final String serviceProvider;
  final String googlePlaceId;
  final Uint8List? mapImage;

  /// When set, this map is not collapsed with another row that shares a Place ID.
  final String mapKey;

  /// Caption under the map. Empty uses the activity name and location.
  final String mapCaption;

  /// Titled shortcuts. The label is the page title, or the URL when none was found.
  final List<PlanPdfLink> links;

  /// Same labels as the plan screen, including Night when set.
  final String weather;

  /// Room name under [dayHeader]. Empty stays on the current room.
  final String? roomHeader;

  /// False opens [dayHeader] with no activity row.
  final bool includeRow;

  const PlanPdfRow({
    required this.dayHeader,
    required this.type,
    required this.name,
    required this.start,
    required this.end,
    required this.duration,
    required this.location,
    required this.details,
    required this.bookingReference,
    this.origin = '',
    this.originCountry = '',
    this.destination = '',
    required this.cost,
    required this.gate,
    required this.baggageClaim,
    required this.roomNumber,
    required this.serviceProvider,
    this.googlePlaceId = '',
    this.mapImage,
    this.mapKey = '',
    this.mapCaption = '',
    this.links = const [],
    this.weather = '',
    this.roomHeader,
    this.includeRow = true,
  });
}

/// One activity link printed as a shortcut.
class PlanPdfLink {
  final String label;
  final String url;

  const PlanPdfLink({required this.label, required this.url});
}

/// File name taken from the plan name, safe to share or download.
String planPdfFilename(String planName) {
  final cleaned = planName
      .trim()
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
      .trim();
  final base = cleaned.isEmpty ? 'plan' : cleaned;
  if (base.toLowerCase().endsWith('.pdf')) return base;
  return '$base.pdf';
}

class _PdfDay {
  final String header;
  final List<PlanPdfRow> activities;

  _PdfDay(this.header, this.activities);
}

class _PdfColumn {
  final String heading;
  final String Function(PlanPdfRow row) value;
  final bool flex;
  final bool headingOneLine;
  final List<String> minBodyLines;

  const _PdfColumn(
    this.heading,
    this.value, {
    this.flex = false,
    this.headingOneLine = false,
    this.minBodyLines = const [],
  });
}

const _pdfColumns = [
  _PdfColumn('Type', _typeCell),
  _PdfColumn('Name', _nameCell, flex: true),
  _PdfColumn('Start', _startCell),
  _PdfColumn('End', _endCell),
  _PdfColumn(
    'Duration',
    _durationCell,
    headingOneLine: true,
    minBodyLines: ['24:00', '3D 10h 17m'],
  ),
  _PdfColumn('Location', _locationCell),
  _PdfColumn('Origin', _originCell),
  _PdfColumn('Origin country', _originCountryCell),
  _PdfColumn('Destination', _destinationCell),
  _PdfColumn('Details', _detailsCell, flex: true),
  _PdfColumn('Confirmation / Booking Reference', _bookingReferenceCell),
  _PdfColumn(
    'Cost',
    _costCell,
    minBodyLines: ['Cost(est):', 'Cost(act):', r'$1,100.00'],
  ),
  _PdfColumn('Gate', _gateCell),
  _PdfColumn('Baggage claim', _baggageClaimCell),
  _PdfColumn('Room number', _roomNumberCell),
  _PdfColumn('Service provider', _serviceProviderCell),
  _PdfColumn('Link', _linksCell),
];

String _linksCell(PlanPdfRow row) {
  return [
    for (final link in row.links)
      if (link.label.trim().isNotEmpty) link.label.trim(),
  ].join('\n');
}

String _typeCell(PlanPdfRow row) => row.type;
String _nameCell(PlanPdfRow row) {
  final weather = row.weather.trim();
  if (weather.isEmpty) return row.name;
  final name = row.name.trim();
  if (name.isEmpty) return weather;
  return '$name\n$weather';
}
String _startCell(PlanPdfRow row) => row.start;
String _endCell(PlanPdfRow row) => row.end;
String _durationCell(PlanPdfRow row) => row.duration;
String _locationCell(PlanPdfRow row) => row.location;
String _originCell(PlanPdfRow row) => row.origin;
String _originCountryCell(PlanPdfRow row) => row.originCountry;
String _destinationCell(PlanPdfRow row) => row.destination;
String _detailsCell(PlanPdfRow row) => row.details;
String _bookingReferenceCell(PlanPdfRow row) => row.bookingReference.trim();
String _costCell(PlanPdfRow row) => row.cost;
String _gateCell(PlanPdfRow row) => row.gate;
String _baggageClaimCell(PlanPdfRow row) => row.baggageClaim;
String _roomNumberCell(PlanPdfRow row) => row.roomNumber;
String _serviceProviderCell(PlanPdfRow row) => row.serviceProvider;

String _tableCell(String value) {
  if (value.trim() == 'not set') return '';
  return value;
}

bool _cellHasValue(String value) {
  final text = value.trim();
  return text.isNotEmpty && text != 'not set';
}

List<_PdfColumn> _columnsInPrint(List<PlanPdfRow> rows) {
  final activities = rows.where((row) => row.includeRow);
  return [
    for (final column in _pdfColumns)
      if (activities.any((row) => _cellHasValue(column.value(row)))) column,
  ];
}

const _compactHeaderSize = 9.0;
const _compactBodySize = 7.0;

bool _isScheduleColumn(_PdfColumn column) {
  return column.heading == 'Start' ||
      column.heading == 'End' ||
      column.heading == 'Duration';
}

/// Name plus every other filled field. Start, end, and duration stay in the caption.
List<_PdfColumn> _compactColumns(List<PlanPdfRow> rows) {
  return [
    for (final column in _pdfColumns)
      if (!_isScheduleColumn(column) &&
          (column.heading == 'Name' ||
              rows.any((row) => _cellHasValue(column.value(row)))))
        column,
  ];
}

String _timePart(String value) {
  final text = value.trim();
  if (text.isEmpty || text == 'not set') return '';
  return text;
}

String _timeKey(PlanPdfRow row) {
  return '${_timePart(row.start)}\u0000${_timePart(row.end)}';
}

String _sameTimeCaption(PlanPdfRow row) {
  final start = _timePart(row.start);
  final end = _timePart(row.end);
  if (start.isEmpty && end.isEmpty) return 'Same time';
  if (end.isEmpty) return 'Same time · $start';
  if (start.isEmpty) return 'Same time · $end';
  return 'Same time · $start - $end';
}

class _PdfBlock {
  final bool compact;
  final List<PlanPdfRow> rows;

  _PdfBlock(this.compact, this.rows);
}

/// A start and end shared by two or more rows becomes one compact block at
/// the first of those rows. Other rows stay in order in the existing table.
List<_PdfBlock> _timeBlocks(List<PlanPdfRow> rows) {
  final included = [for (final row in rows) if (row.includeRow) row];
  final counts = <String, int>{};
  for (final row in included) {
    final key = _timeKey(row);
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final consumed = <String>{};
  final blocks = <_PdfBlock>[];
  final plain = <PlanPdfRow>[];
  void flushPlain() {
    if (plain.isEmpty) return;
    blocks.add(_PdfBlock(false, List<PlanPdfRow>.from(plain)));
    plain.clear();
  }

  for (final row in included) {
    final key = _timeKey(row);
    if ((counts[key] ?? 0) < 2) {
      plain.add(row);
      continue;
    }
    if (consumed.contains(key)) continue;
    flushPlain();
    consumed.add(key);
    blocks.add(
      _PdfBlock(true, [
        for (final item in included)
          if (_timeKey(item) == key) item,
      ]),
    );
  }
  flushPlain();
  return blocks;
}

List<_PdfDay> _daysInOrder(List<PlanPdfRow> rows) {
  final days = <_PdfDay>[];
  for (final row in rows) {
    final header = row.dayHeader;
    if (header != null) {
      days.add(_PdfDay(header, row.includeRow ? [row] : []));
    } else if (row.includeRow) {
      if (days.isEmpty) days.add(_PdfDay('', []));
      days.last.activities.add(row);
    }
  }
  return days;
}

class _PdfRoom {
  final String header;
  final List<PlanPdfRow> rows;

  _PdfRoom(this.header, this.rows);
}

/// Rooms inside one day. A row with [PlanPdfRow.roomHeader] opens a room.
/// Rows after it stay in that room until the next header.
List<_PdfRoom> _pdfRooms(List<PlanPdfRow> rows) {
  final rooms = <_PdfRoom>[];
  for (final row in rows) {
    final header = row.roomHeader?.trim() ?? '';
    if (header.isNotEmpty) {
      rooms.add(_PdfRoom(header, [row]));
      continue;
    }
    if (rooms.isEmpty) {
      rooms.add(_PdfRoom('', [row]));
      continue;
    }
    rooms.last.rows.add(row);
  }
  return rooms;
}

const _bodyFontSize = 8.0;
const _headerFontSize = 10.0;
const _cellPadding = 4.0;

double _lineWidth(PdfFont font, String text, double fontSize) {
  if (text.isEmpty) return 0;
  return font.stringMetrics(text).advanceWidth * fontSize;
}

double _headingMinWidth(
  PdfFont font,
  _PdfColumn column, {
  double headerSize = _headerFontSize,
}) {
  final heading = column.heading.trim();
  if (heading.isEmpty) return 0;
  if (column.headingOneLine) {
    return _lineWidth(font, heading, headerSize);
  }
  var widest = 0.0;
  for (final word in heading.split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    final width = _lineWidth(font, word, headerSize);
    if (width > widest) widest = width;
  }
  return widest;
}

double _columnMinWidth(
  PdfFont headerFont,
  PdfFont bodyFont,
  _PdfColumn column,
  List<PlanPdfRow> activities, {
  double headerSize = _headerFontSize,
  double bodySize = _bodyFontSize,
}) {
  var widest = _headingMinWidth(headerFont, column, headerSize: headerSize);
  void consider(String text) {
    for (final line in text.split('\n')) {
      final width = _lineWidth(bodyFont, line.trim(), bodySize);
      if (width > widest) widest = width;
    }
  }

  for (final extra in column.minBodyLines) {
    consider(extra);
  }
  for (final row in activities) {
    consider(_tableCell(column.value(row)));
  }
  return widest + _cellPadding * 2 + 1;
}

/// Per-day widths from printed values. Empty columns get none. Leftover goes
/// to Name and Details.
Map<int, pw.TableColumnWidth> _balancedColumnWidths(
  PdfFont headerFont,
  PdfFont bodyFont,
  List<PlanPdfRow> activities,
  List<_PdfColumn> columns,
  double maxWidth, {
  double headerSize = _headerFontSize,
  double bodySize = _bodyFontSize,
}) {
  final mins = [
    for (final column in columns)
      _columnMinWidth(
        headerFont,
        bodyFont,
        column,
        activities,
        headerSize: headerSize,
        bodySize: bodySize,
      ),
  ];
  final flexIndexes = [
    for (var index = 0; index < columns.length; index++)
      if (columns[index].flex) index,
  ];
  var fixed = 0.0;
  var flexMin = 0.0;
  for (var index = 0; index < columns.length; index++) {
    if (columns[index].flex) {
      flexMin += mins[index];
    } else {
      fixed += mins[index];
    }
  }
  final widths = List<double>.from(mins);
  if (flexIndexes.isNotEmpty) {
    final leftover = maxWidth - fixed;
    final share = leftover > 0 ? leftover / flexIndexes.length : 0.0;
    for (final index in flexIndexes) {
      widths[index] = share > mins[index] ? share : mins[index];
    }
    final used = widths.fold<double>(0, (sum, width) => sum + width);
    if (used > maxWidth && leftover > 0) {
      final scale = leftover / flexMin;
      for (final index in flexIndexes) {
        widths[index] = mins[index] * scale;
      }
    }
  }
  return {
    for (var index = 0; index < columns.length; index++)
      index: pw.FixedColumnWidth(widths[index]),
  };
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// Generation clock in the plan zone: mm/dd/yy plus the plan clock and zone name.
String weatherForecastNote(
  DateTime generatedAt,
  String timeZone, {
  String timeFormat = '24',
}) {
  final clock = clockInZone(generatedAt, timeZone);
  final month = _twoDigits(clock.month);
  final day = _twoDigits(clock.day);
  final year = _twoDigits(clock.year % 100);
  final zone = clock.abbreviation.trim();
  final stamp =
      '$month/$day/$year ${formatClock(clock.hour, clock.minute, timeFormat)}';
  final when = zone.isEmpty ? stamp : '$stamp $zone';
  return 'Weather forecast as of $when.';
}

bool _rowsHaveWeather(List<PlanPdfRow> rows) {
  return rows.any((row) => row.includeRow && row.weather.trim().isNotEmpty);
}

/// Local clock of the device that builds the file: mm/dd/yy plus the plan clock.
String _generatedLabel(DateTime time, String timeFormat) {
  final month = _twoDigits(time.month);
  final day = _twoDigits(time.day);
  final year = _twoDigits(time.year % 100);
  return 'Generated: $month/$day/$year ${formatClock(time.hour, time.minute, timeFormat)}';
}

pw.Table _dayTable(
  List<PlanPdfRow> activities,
  List<_PdfColumn> columns,
  Map<int, pw.TableColumnWidth> columnWidths, {
  double headerSize = _headerFontSize,
  double bodySize = _bodyFontSize,
}) {
  return pw.TableHelper.fromTextArray(
    headers: [for (final column in columns) column.heading],
    data: [
      for (final row in activities)
        [
          for (final column in columns)
            column.heading == 'Link' ? row.links : _tableCell(column.value(row)),
        ],
    ],
    border: pw.TableBorder.all(width: 0.4),
    headerStyle: pw.TextStyle(
      fontWeight: pw.FontWeight.bold,
      fontSize: headerSize,
    ),
    cellStyle: pw.TextStyle(
      fontWeight: pw.FontWeight.normal,
      fontSize: bodySize,
    ),
    cellAlignment: pw.Alignment.topLeft,
    headerAlignment: pw.Alignment.topLeft,
    cellPadding: const pw.EdgeInsets.all(4),
    columnWidths: columnWidths,
    tableWidth: pw.TableWidth.min,
    cellBuilder: (index, cell, rowNum) => _pdfLinkWidgets(cell, bodySize),
  );
}

pw.Widget? _pdfLinkWidgets(dynamic cell, double bodySize) {
  if (cell is! List<PlanPdfLink>) return null;
  if (cell.isEmpty) return pw.SizedBox();
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      for (final link in cell)
        pw.UrlLink(
          destination: link.url,
          child: pw.Text(
            link.label,
            style: pw.TextStyle(
              fontSize: bodySize,
              color: PdfColors.blue,
              decoration: pw.TextDecoration.underline,
            ),
          ),
        ),
    ],
  );
}

String _mapCaption(PlanPdfRow row) {
  final caption = row.mapCaption.trim();
  if (caption.isNotEmpty) return caption;
  final name = row.name.trim();
  final location = row.location.trim();
  if (name.isNotEmpty && location.isNotEmpty && name != location) {
    return '$name - $location';
  }
  if (name.isNotEmpty) return name;
  if (location.isNotEmpty) return location;
  return 'Map';
}

/// Rows that print a map. Place maps collapse by Place ID. A flight path uses [PlanPdfRow.mapKey].
List<PlanPdfRow> mapsToPrint(List<PlanPdfRow> activities) {
  final rows = <PlanPdfRow>[];
  final seen = <String>{};
  for (final row in activities) {
    final image = row.mapImage;
    if (image == null || image.isEmpty) continue;
    final key = row.mapKey.trim().isNotEmpty
        ? row.mapKey.trim()
        : row.googlePlaceId.trim();
    if (key.isNotEmpty && !seen.add(key)) continue;
    rows.add(row);
  }
  return rows;
}

/// One Google Map per Place ID on this day, in itinerary order.
List<pw.Widget> _dayMaps(List<PlanPdfRow> activities, double maxWidth) {
  final blocks = <pw.Widget>[];
  for (final row in mapsToPrint(activities)) {
    final image = row.mapImage;
    if (image == null || image.isEmpty) continue;
    blocks
      ..add(pw.SizedBox(height: 12))
      ..add(
        pw.Image(
          pw.MemoryImage(image),
          width: maxWidth,
          height: 220,
          fit: row.mapKey.trim().isNotEmpty
              ? pw.BoxFit.contain
              : pw.BoxFit.cover,
        ),
      )
      ..add(pw.SizedBox(height: 6))
      ..add(
        pw.Text(
          _mapCaption(row),
          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
        ),
      );
  }
  return blocks;
}

/// Banner at about 1200×400. The plan name sits on the lower left.
pw.Widget _titleBanner(Uint8List bytes, String name, double width) {
  final height = (width / 3).clamp(72.0, 150.0);
  return pw.SizedBox(
    width: width,
    height: height,
    child: pw.Stack(
      children: [
        pw.Positioned.fill(
          child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.cover),
        ),
        pw.Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: pw.Container(
            height: 46,
            decoration: const pw.BoxDecoration(
              gradient: pw.LinearGradient(
                begin: pw.Alignment.topCenter,
                end: pw.Alignment.bottomCenter,
                colors: [PdfColor(0, 0, 0, 0), PdfColor(0, 0, 0, 0.55)],
              ),
            ),
          ),
        ),
        pw.Positioned(
          left: 10,
          right: 10,
          bottom: 8,
          child: pw.Text(
            name,
            style: pw.TextStyle(
              color: PdfColors.white,
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
      ],
    ),
  );
}

/// PDF of the plan header and one table for each day, in the order given.
/// A day header with no activity rows is still drawn, with an empty table.
/// [titleImage] replaces the plain name on the first page with the banner.
Future<Uint8List> buildPlanPdf({
  required String name,
  required String destination,
  required String start,
  required String end,
  required List<PlanPdfRow> rows,
  bool landscape = true,
  bool showDestination = true,
  Uint8List? titleImage,
  String timeZone = '',
  DateTime? generatedAt,
  bool compactSharedTimes = false,
  String timeFormat = '24',
}) async {
  final document = pw.Document();
  final days = _daysInOrder(rows);
  final format = landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
  final headerFont = PdfFont.helveticaBold(document.document);
  final bodyFont = PdfFont.helvetica(document.document);
  final generatedAtTime = generatedAt ?? DateTime.now();
  final generated = _generatedLabel(generatedAtTime.toLocal(), timeFormat);
  final forecastNote = _rowsHaveWeather(rows)
      ? weatherForecastNote(generatedAtTime, timeZone, timeFormat: timeFormat)
      : null;
  final chrome = const pw.TextStyle(fontSize: 9);
  document.addPage(
    pw.MultiPage(
      pageFormat: format,
      header: (context) {
        if (context.pageNumber <= 1) return pw.SizedBox.shrink();
        return pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Text(
            name,
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
        );
      },
      footer: (context) {
        final row = pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(generated, style: chrome),
            pw.Text(
              '${context.pageNumber} of ${context.pagesCount}',
              style: chrome,
            ),
          ],
        );
        final note = forecastNote;
        if (note == null || context.pageNumber > 1) {
          return pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8),
            child: row,
          );
        }
        return pw.Padding(
          padding: const pw.EdgeInsets.only(top: 8),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              row,
              pw.SizedBox(height: 2),
              pw.Text(note, style: const pw.TextStyle(fontSize: 8)),
            ],
          ),
        );
      },
      build: (context) {
        final banner = titleImage;
        final blocks = <pw.Widget>[
          if (banner != null && banner.isNotEmpty)
            _titleBanner(banner, name, format.availableWidth)
          else
            pw.Text(
              name,
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
          pw.SizedBox(height: 8),
          if (showDestination)
            pw.Text(
              'Destination: $destination',
              style: const pw.TextStyle(fontSize: 10),
            ),
          pw.Text('Start: $start', style: const pw.TextStyle(fontSize: 10)),
          pw.Text('End: $end', style: const pw.TextStyle(fontSize: 10)),
          pw.SizedBox(height: 16),
        ];
        void addTables(List<PlanPdfRow> activities) {
          if (!compactSharedTimes) {
            final columns = _columnsInPrint(activities);
            if (columns.isEmpty) return;
            blocks.add(
              _dayTable(
                activities,
                columns,
                _balancedColumnWidths(
                  headerFont,
                  bodyFont,
                  activities,
                  columns,
                  format.availableWidth,
                ),
              ),
            );
            return;
          }
          final timeBlocks = _timeBlocks(activities);
          for (var index = 0; index < timeBlocks.length; index++) {
            final block = timeBlocks[index];
            if (index > 0) blocks.add(pw.SizedBox(height: 8));
            final headerSize = block.compact ? _compactHeaderSize : _headerFontSize;
            final bodySize = block.compact ? _compactBodySize : _bodyFontSize;
            final columns = block.compact
                ? _compactColumns(block.rows)
                : _columnsInPrint(block.rows);
            if (columns.isEmpty) continue;
            if (block.compact) {
              blocks
                ..add(
                  pw.Text(
                    _sameTimeCaption(block.rows.first),
                    style: pw.TextStyle(
                      fontSize: _compactHeaderSize,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                )
                ..add(pw.SizedBox(height: 4));
            }
            blocks.add(
              _dayTable(
                block.rows,
                columns,
                _balancedColumnWidths(
                  headerFont,
                  bodyFont,
                  block.rows,
                  columns,
                  format.availableWidth,
                  headerSize: headerSize,
                  bodySize: bodySize,
                ),
                headerSize: headerSize,
                bodySize: bodySize,
              ),
            );
          }
        }

        for (final day in days) {
          if (day.header.isNotEmpty) {
            blocks
              ..add(pw.SizedBox(height: 12))
              ..add(
                pw.Text(
                  day.header,
                  style: pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              )
              ..add(pw.SizedBox(height: 6));
          }
          final rooms = _pdfRooms(day.activities);
          final nested = rooms.any((room) => room.header.isNotEmpty);
          if (!nested) {
            addTables(day.activities);
          } else {
            for (final room in rooms) {
              if (room.header.isNotEmpty) {
                blocks
                  ..add(pw.SizedBox(height: 6))
                  ..add(
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(left: 12),
                      child: pw.Text(
                        room.header,
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  )
                  ..add(pw.SizedBox(height: 4));
              }
              addTables(room.rows);
            }
          }
          blocks.addAll(_dayMaps(day.activities, format.availableWidth));
        }
        return blocks;
      },
    ),
  );
  return document.save();
}
