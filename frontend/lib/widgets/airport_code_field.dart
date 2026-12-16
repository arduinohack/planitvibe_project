import 'package:flutter/material.dart';
import '../models/airport.dart';
import '../utils/airports.dart';

/// Type-ahead for one airport code. The list is already cached.
class AirportCodeField extends StatefulWidget {
  final TextEditingController controller;
  final List<Airport> airports;
  final String label;
  final ValueChanged<Airport> onAirport;
  final ValueChanged<String>? onText;
  final bool enabled;

  const AirportCodeField({
    super.key,
    required this.controller,
    required this.airports,
    required this.label,
    required this.onAirport,
    this.onText,
    this.enabled = true,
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
        if (!widget.enabled) return const Iterable<Airport>.empty();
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
          enabled: widget.enabled,
          style: const TextStyle(fontSize: 13),
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            isDense: true,
            labelText: widget.label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: const TextStyle(fontSize: 10, letterSpacing: 0),
            floatingLabelStyle: const TextStyle(fontSize: 10, letterSpacing: 0),
          ),
          onChanged: widget.enabled
              ? (value) {
                  widget.onText?.call(value);
                  _confirm(value);
                }
              : null,
          onSubmitted: widget.enabled ? (_) => onSubmitted() : null,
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
