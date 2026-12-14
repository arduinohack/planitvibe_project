import 'package:flutter/material.dart';

/// One line of activity Details. [kind] is text, bullet, or number.
class DetailsPiece {
  final String kind;
  final String text;
  final int? number;

  const DetailsPiece._(this.kind, this.text, this.number);

  const DetailsPiece.text(String text) : this._('text', text, null);

  const DetailsPiece.bullet(String text) : this._('bullet', text, null);

  const DetailsPiece.number(int number, String text)
    : this._('number', text, number);

  bool get isList => kind == 'bullet' || kind == 'number';
}

final RegExp _bulletLine = RegExp(r'^\s*[-*]\s+(.*)$');
final RegExp _numberLine = RegExp(r'^\s*(\d+)[.)]\s+(.*)$');

/// Lines that start with `- `, `* `, or `1. `.
List<DetailsPiece> parseDetailsPieces(String text) {
  final pieces = <DetailsPiece>[];
  for (final raw in text.split('\n')) {
    final bullet = _bulletLine.firstMatch(raw);
    if (bullet != null) {
      pieces.add(DetailsPiece.bullet(bullet.group(1) ?? ''));
      continue;
    }
    final number = _numberLine.firstMatch(raw);
    if (number != null) {
      pieces.add(
        DetailsPiece.number(
          int.parse(number.group(1)!),
          number.group(2) ?? '',
        ),
      );
      continue;
    }
    pieces.add(DetailsPiece.text(raw));
  }
  return pieces;
}

bool detailsHasListMarkers(String text) {
  return parseDetailsPieces(text).any((piece) => piece.isList);
}

/// Stored Markdown when [richText] is off or the text has no list markers.
/// List markers become bullet and number lines when [richText] is on.
String detailsForDisplay(String? details, {required bool richText}) {
  final text = details?.trim() ?? '';
  if (text.isEmpty || !richText || !detailsHasListMarkers(text)) return text;
  final lines = <String>[];
  for (final piece in parseDetailsPieces(text.trim())) {
    if (piece.kind == 'bullet') {
      lines.add('• ${piece.text}');
    } else if (piece.kind == 'number') {
      lines.add('${piece.number}. ${piece.text}');
    } else {
      lines.add(piece.text);
    }
  }
  return lines.join('\n');
}

String _lineBody(String line) {
  final bullet = _bulletLine.firstMatch(line);
  if (bullet != null) return bullet.group(1) ?? '';
  final number = _numberLine.firstMatch(line);
  if (number != null) return number.group(2) ?? '';
  return line;
}

bool _isBulletLine(String line) => _bulletLine.hasMatch(line);

bool _isNumberLine(String line) => _numberLine.hasMatch(line);

/// Rewrites the selected lines as a bulleted or numbered list.
/// The same button again removes that list marker.
String transformDetailsLines(List<String> lines, {required bool numbered}) {
  final filled = [for (final line in lines) if (line.trim().isNotEmpty) line];
  final removeBullets =
      !numbered && filled.isNotEmpty && filled.every(_isBulletLine);
  final removeNumbers =
      numbered && filled.isNotEmpty && filled.every(_isNumberLine);
  if (removeBullets || removeNumbers) {
    return [
      for (final line in lines)
        if (line.trim().isEmpty) line else _lineBody(line),
    ].join('\n');
  }
  var count = 1;
  final next = <String>[];
  for (final line in lines) {
    if (line.trim().isEmpty) {
      next.add(line);
      continue;
    }
    final body = _lineBody(line);
    if (numbered) {
      next.add('$count. $body');
      count += 1;
    } else {
      next.add('- $body');
    }
  }
  return next.join('\n');
}

int _lineStart(String text, int index) {
  if (index <= 0) return 0;
  final found = text.lastIndexOf('\n', index - 1);
  return found < 0 ? 0 : found + 1;
}

int _lineEnd(String text, int index) {
  if (index < 0) return text.length;
  final found = text.indexOf('\n', index);
  return found < 0 ? text.length : found;
}

/// Applies a list to the lines touched by the field selection.
void applyDetailsList(
  TextEditingController controller, {
  required bool numbered,
}) {
  final original = controller.text;
  if (original.isEmpty) {
    final inserted = numbered ? '1. ' : '- ';
    controller.value = TextEditingValue(
      text: inserted,
      selection: TextSelection.collapsed(offset: inserted.length),
    );
    return;
  }
  final selection = controller.selection;
  var from = selection.start;
  var to = selection.end;
  if (from < 0 || to < 0) {
    from = original.length;
    to = original.length;
  }
  if (from > to) {
    final swap = from;
    from = to;
    to = swap;
  }
  final start = _lineStart(original, from);
  var end = _lineEnd(original, to);
  if (to > from && to > 0 && original[to - 1] == '\n') {
    final trimmed = to - 1;
    end = trimmed < start ? _lineEnd(original, from) : trimmed;
  }
  final next = transformDetailsLines(
    original.substring(start, end).split('\n'),
    numbered: numbered,
  );
  final updated = original.replaceRange(start, end, next);
  final cursor = start + next.length;
  controller.value = TextEditingValue(
    text: updated,
    selection: TextSelection.collapsed(offset: cursor),
  );
}

/// Details on an activity card. List markers stay plain text until [richText].
class DetailsCardLine extends StatelessWidget {
  final String text;
  final bool richText;

  const DetailsCardLine({
    super.key,
    required this.text,
    required this.richText,
  });

  @override
  Widget build(BuildContext context) {
    final shown = text.trim();
    if (!richText || !detailsHasListMarkers(shown)) {
      return Text.rich(
        TextSpan(
          children: [
            const TextSpan(
              text: 'Details: ',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(text: shown),
          ],
        ),
      );
    }
    final pieces = parseDetailsPieces(shown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Details:',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        for (final piece in pieces)
          if (piece.kind == 'bullet')
            _DetailsMarkerLine(marker: '•', text: piece.text)
          else if (piece.kind == 'number')
            _DetailsMarkerLine(marker: '${piece.number}.', text: piece.text)
          else if (piece.text.isNotEmpty)
            Text(piece.text),
      ],
    );
  }
}

class _DetailsMarkerLine extends StatelessWidget {
  final String marker;
  final String text;

  const _DetailsMarkerLine({required this.marker, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 28, child: Text(marker)),
        Expanded(child: Text(text)),
      ],
    );
  }
}

/// Bulleted and numbered list buttons for the activity Details field.
class DetailsListToolbar extends StatelessWidget {
  final TextEditingController controller;

  const DetailsListToolbar({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          OutlinedButton(
            onPressed: () => applyDetailsList(controller, numbered: false),
            child: const Text('• List'),
          ),
          OutlinedButton(
            onPressed: () => applyDetailsList(controller, numbered: true),
            child: const Text('1. List'),
          ),
        ],
      ),
    );
  }
}
