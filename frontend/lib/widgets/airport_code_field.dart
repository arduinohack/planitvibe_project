import 'package:flutter/material.dart';
import '../models/airport.dart';
import '../utils/airports.dart';

/// Type-ahead for one airport code. The list is already cached.
class AirportCodeField extends StatefulWidget {
  final TextEditingController controller;
  final List<Airport> airports;
  final String label;
  final ValueChanged<Airport> onAirport;

  const AirportCodeField({
    super.key,
    required this.controller,
    required this.airports,
    required this.label,
    required this.onAirport,
  });

  @override
  State<AirportCodeField> createState() => _AirportCodeFieldState();
}

class _AirportCodeFieldState extends State<AirportCodeField> {
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _confirm(String text) {
    final match = airportForCompletedCode(widget.airports, text);
    if (match == null) return;
    if (widget.controller.text != match.code) {
      widget.controller.value = TextEditingValue(
        text: match.code,
        selection: const TextSelection.collapsed(offset: 3),
      );
    }
    widget.onAirport(match);
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<Airport>(
      textEditingController: widget.controller,
      focusNode: _focusNode,
      displayStringForOption: (airport) => airport.code,
      optionsBuilder: (value) {
        return filterAirports(widget.airports, value.text);
      },
      onSelected: (airport) {
        widget.controller.text = airport.code;
        widget.onAirport(airport);
      },
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(labelText: widget.label),
          onChanged: _confirm,
          onSubmitted: (_) => onSubmitted(),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        final rows = options.toList();
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 420),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final airport = rows[index];
                  return ListTile(
                    dense: true,
                    title: Text(airportSuggestionLabel(airport)),
                    onTap: () => onSelected(airport),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
