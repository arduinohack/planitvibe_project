import 'dart:async';

import 'package:flutter/material.dart';

import '../providers/plan_provider.dart';

/// Wide screens lay a group's controls in two columns. Narrow screens stack them.
const activityFormWideWidth = 600.0;

/// Keeps the add and edit form from stretching across a large window.
const activityFormMaxWidth = 880.0;

const activityFormIdentity = 'Identity';
const activityFormTiming = 'Timing';
const activityFormPlace = 'Place';
const activityFormLogistics = 'Logistics';
const activityFormLinks = 'Links';
const activityFormNotes = 'Notes';
const activityFormOther = 'Other';

const activityFormGroupOrder = <String>[
  activityFormIdentity,
  activityFormTiming,
  activityFormPlace,
  activityFormLogistics,
  activityFormLinks,
  activityFormNotes,
  activityFormOther,
];

const placeSearchDebounce = Duration(milliseconds: 300);

/// One labeled block on the activity form. An empty block is omitted.
class ActivityFormSection {
  final String label;
  final List<Widget> children;

  const ActivityFormSection({required this.label, required this.children});
}

/// A control that keeps its own row when the group is two columns wide.
class ActivityFormSpan extends StatelessWidget {
  final Widget child;

  const ActivityFormSpan({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

class ActivityFormGroup extends StatelessWidget {
  final String label;
  final List<Widget> children;

  const ActivityFormGroup({
    super.key,
    required this.label,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide =
              constraints.maxWidth.isFinite &&
              constraints.maxWidth >= activityFormWideWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label, style: Theme.of(context).textTheme.titleMedium),
              ..._activityFormControlRows(children, wide: wide),
            ],
          );
        },
      ),
    );
  }
}

Widget _unwrapFormSpan(Widget child) {
  if (child is ActivityFormSpan) return child.child;
  return child;
}

/// Pairs consecutive controls at wide widths. A span always takes a full row.
/// One control on its own stays full width. A leftover after a pair sits in
/// the left column.
List<Widget> _activityFormControlRows(
  List<Widget> children, {
  required bool wide,
}) {
  if (!wide) {
    return [for (final child in children) _unwrapFormSpan(child)];
  }
  final rows = <Widget>[];
  final pending = <Widget>[];

  void takePair() {
    if (pending.isEmpty) return;
    if (pending.length == 1) {
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: pending.first),
            const SizedBox(width: 12),
            const Expanded(child: SizedBox.shrink()),
          ],
        ),
      );
    } else {
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: pending[0]),
            const SizedBox(width: 12),
            Expanded(child: pending[1]),
          ],
        ),
      );
    }
    pending.clear();
  }

  for (final child in children) {
    if (child is ActivityFormSpan) {
      takePair();
      rows.add(child.child);
      continue;
    }
    pending.add(child);
    if (pending.length == 2) takePair();
  }
  if (pending.length == 1 && rows.isEmpty) {
    rows.add(pending.first);
    pending.clear();
  }
  takePair();
  return rows;
}

/// Lays [first] and [second] in a row at [activityFormWideWidth] and up.
class ActivityFormPair extends StatelessWidget {
  final Widget first;
  final Widget second;

  const ActivityFormPair({
    super.key,
    required this.first,
    required this.second,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth.isFinite &&
            constraints.maxWidth >= activityFormWideWidth;
        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 12),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

Widget activityFormSections(List<ActivityFormSection> sections) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final section in sections)
        if (section.children.isNotEmpty)
          ActivityFormGroup(label: section.label, children: section.children),
    ],
  );
}

/// What a chosen place stores. [placeName] is shown. [location] overwrites Location.
class PlaceSelection {
  final String googlePlaceId;
  final String placeName;
  final String location;

  const PlaceSelection({
    required this.googlePlaceId,
    required this.placeName,
    required this.location,
  });
}

/// Search Places opens with the Location text, trimmed.
String placeSearchOpeningQuery(String location) => location.trim();

/// Name shown after a pick. A stored id with no name stays "Selected place".
String selectedPlaceLabel({
  required String placeName,
  required String placeId,
}) {
  final id = placeId.trim();
  if (id.isEmpty) return '';
  final name = placeName.trim();
  if (name.isEmpty || name == id) return 'Selected place';
  return name;
}

/// Label for one Search Places row. An ID-only place uses the query text.
String placeSearchResultLabel({
  required PlaceSuggestion place,
  required String query,
}) {
  final id = place.placeId.trim();
  final name = place.name.trim();
  if (name.isEmpty || name == id) {
    final typed = query.trim();
    if (typed.isEmpty || typed == id) return 'Selected place';
    return typed;
  }
  if (place.address.trim().isEmpty) return name;
  return '$name, ${place.address.trim()}';
}

/// Place ID, shown name, and Location text.
/// Location is the display name, the formatted address when that name is empty,
/// or the search query for an ID-only row.
PlaceSelection applySearchedPlace({
  required PlaceSuggestion place,
  required String query,
}) {
  final id = place.placeId.trim();
  final named = place.name.trim();
  final address = place.address.trim();
  final typed = query.trim();
  final display = named.isEmpty || named == id ? '' : named;
  final fallbackQuery = typed.isEmpty || typed == id ? '' : typed;
  final location = display.isNotEmpty
      ? display
      : (address.isNotEmpty ? address : fallbackQuery);
  final shown = display.isNotEmpty
      ? display
      : (address.isNotEmpty ? address : fallbackQuery);
  return applyPlaceSelection(placeId: id, name: shown, location: location);
}

/// Stores the Place ID, the name to show, and the Location text.
PlaceSelection applyPlaceSelection({
  required String placeId,
  required String name,
  String? location,
}) {
  final shown = name.trim();
  return PlaceSelection(
    googlePlaceId: placeId.trim(),
    placeName: shown,
    location: location == null ? shown : location.trim(),
  );
}

/// Search Places rows. A response message is shown once and does not hide rows.
class PlaceSearchResultList extends StatelessWidget {
  final List<PlaceSuggestion> places;
  final String query;
  final String? message;
  final ValueChanged<PlaceSuggestion> onSelected;

  const PlaceSearchResultList({
    super.key,
    required this.places,
    required this.query,
    required this.onSelected,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    final note = message?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(note),
          ),
        for (final place in places)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => onSelected(place),
              child: Text(
                placeSearchResultLabel(place: place, query: query),
                textAlign: TextAlign.start,
              ),
            ),
          ),
      ],
    );
  }
}

class PlaceSearchPick {
  final PlaceSuggestion place;
  final String query;

  const PlaceSearchPick({required this.place, required this.query});
}

/// Search Places dialog. [openingQuery] is the Location text.
class PlaceSearchDialog extends StatefulWidget {
  final String openingQuery;
  final Future<PlaceSearchResult> Function(String query) onSearch;

  const PlaceSearchDialog({
    super.key,
    required this.openingQuery,
    required this.onSearch,
  });

  @override
  State<PlaceSearchDialog> createState() => _PlaceSearchDialogState();
}

class _PlaceSearchDialogState extends State<PlaceSearchDialog> {
  late final TextEditingController _query;
  Timer? _timer;
  int _seq = 0;
  List<PlaceSuggestion> _places = const [];
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(text: widget.openingQuery);
    final opening = widget.openingQuery.trim();
    if (opening.isNotEmpty) {
      final seq = ++_seq;
      _timer = Timer(placeSearchDebounce, () => _run(opening, seq));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _schedule(String value) {
    _timer?.cancel();
    final query = value.trim();
    final seq = ++_seq;
    setState(() {
      _places = const [];
      _message = null;
      _error = null;
    });
    if (query.isEmpty) return;
    _timer = Timer(placeSearchDebounce, () => _run(query, seq));
  }

  Future<void> _run(String query, int seq) async {
    final result = await widget.onSearch(query);
    if (!mounted || seq != _seq) return;
    if (result.status == 401) return;
    setState(() {
      if (result.status != 200) {
        _places = const [];
        _error = result.error ?? 'Could not search places';
        _message = null;
        return;
      }
      _places = result.places;
      _message = result.message;
      _error = result.places.isEmpty ? 'No places found' : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    var sheetWidth = screenWidth - 80;
    if (sheetWidth < 280) sheetWidth = screenWidth - 32;
    if (sheetWidth > 480) sheetWidth = 480;
    return AlertDialog(
      title: const Text('Search Places'),
      content: SizedBox(
        width: sheetWidth,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _query,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Search places'),
                onChanged: _schedule,
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              PlaceSearchResultList(
                places: _places,
                query: _query.text,
                message: _message,
                onSelected: (place) {
                  Navigator.pop(
                    context,
                    PlaceSearchPick(place: place, query: _query.text),
                  );
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// The chosen place name, Search Places, and Clear. The Place ID stays hidden.
class SelectedPlaceLine extends StatelessWidget {
  final String placeName;
  final String placeId;
  final VoidCallback? onSearch;
  final VoidCallback? onClear;

  const SelectedPlaceLine({
    super.key,
    required this.placeName,
    required this.placeId,
    this.onSearch,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final label = selectedPlaceLabel(placeName: placeName, placeId: placeId);
    final stored = placeId.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label.isNotEmpty)
            Text(label, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                onPressed: onSearch,
                child: const Text('Search Places'),
              ),
              if (stored)
                OutlinedButton(
                  onPressed: onClear,
                  child: const Text('Clear'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
