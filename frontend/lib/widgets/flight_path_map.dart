import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/plan_provider.dart';
import '../utils/flight_path.dart';

/// Bytes for one flight path, shared by the card and the PDF.
class FlightPathMapCache {
  final Map<String, Uint8List?> _images = {};

  bool has(String key) => _images.containsKey(key);

  Uint8List? read(String key) => _images[key];

  void write(String key, Uint8List? bytes) {
    if (key.isEmpty) return;
    if (bytes == null || bytes.isEmpty) {
      _images[key] = null;
      return;
    }
    _images[key] = Uint8List.fromList(bytes);
  }
}

final flightPathMapCache = FlightPathMapCache();

/// Static map of a flight. A failed load leaves this empty.
class FlightPathMap extends StatefulWidget {
  final String planId;
  final List<FlightStop> stops;
  final String? token;
  final FlightPathMapCache? cache;
  final Future<PlanPlaceMapResult> Function(List<FlightStop> stops)? load;

  /// Shown when the image does not load. Empty keeps the failed map hidden.
  final String unavailableMessage;

  const FlightPathMap({
    super.key,
    required this.planId,
    required this.stops,
    this.token,
    this.cache,
    this.load,
    this.unavailableMessage = '',
  });

  @override
  State<FlightPathMap> createState() => _FlightPathMapState();
}

class _FlightPathMapState extends State<FlightPathMap> {
  Uint8List? _bytes;
  bool _loading = false;

  FlightPathMapCache get _cache => widget.cache ?? flightPathMapCache;

  @override
  void initState() {
    super.initState();
    _prime();
  }

  @override
  void didUpdateWidget(FlightPathMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (flightPathCacheKey(oldWidget.planId, oldWidget.stops) ==
        flightPathCacheKey(widget.planId, widget.stops)) {
      return;
    }
    _prime();
    setState(() {});
  }

  void _prime() {
    if (widget.stops.length < 2) {
      _bytes = null;
      _loading = false;
      return;
    }
    final key = flightPathCacheKey(widget.planId, widget.stops);
    if (_cache.has(key)) {
      _bytes = _cache.read(key);
      _loading = false;
      return;
    }
    final token = widget.token;
    if ((token == null || token.isEmpty) && widget.load == null) {
      _bytes = null;
      _loading = false;
      return;
    }
    _bytes = null;
    _loading = true;
    _fetch(key, token);
  }

  Future<void> _fetch(String key, String? token) async {
    PlanPlaceMapResult result;
    try {
      result = widget.load != null
          ? await widget.load!(widget.stops)
          : await context.read<PlanProvider>().fetchPlanFlightMap(
              planId: widget.planId,
              stops: [for (final stop in widget.stops) stop.token],
              token: token,
            );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _bytes = null;
        _loading = false;
      });
      return;
    }
    if (!mounted) return;
    if (flightPathCacheKey(widget.planId, widget.stops) != key) return;
    final bytes = result.status == 200 ? result.bytes : null;
    if (bytes != null && bytes.isNotEmpty) _cache.write(key, bytes);
    setState(() {
      _bytes = bytes != null && bytes.isNotEmpty ? bytes : null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null || bytes.isEmpty) {
      final message = widget.unavailableMessage.trim();
      if (!_loading) {
        if (message.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(message),
        );
      }
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    final caption = flightPathCaption(widget.stops);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: caption.isEmpty ? 'Flight path' : 'Flight path $caption',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Image.memory(
                  bytes,
                  height: 180,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
          if (caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(caption, style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
