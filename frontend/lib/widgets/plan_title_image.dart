import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/plan_title_image.dart';
import '../utils/stencil_image.dart';
import '../utils/stencil_picker.dart';

/// Memory cache of plan banners, keyed by plan id. Null means the plan has none.
class PlanTitleImageCache {
  final Map<String, Uint8List?> _images = {};

  bool has(String planId) => _images.containsKey(planId.trim());

  Uint8List? read(String planId) => _images[planId.trim()];

  void write(String planId, Uint8List? bytes) {
    final id = planId.trim();
    if (id.isEmpty) return;
    if (bytes == null || bytes.isEmpty) {
      _images[id] = null;
      return;
    }
    _images[id] = Uint8List.fromList(bytes);
  }
}

final planTitleImageCache = PlanTitleImageCache();

/// Plan name, and the header banner when this plan has a title image.
/// Editors also get stencil, upload, and remove.
class PlanTitleImageHeader extends StatefulWidget {
  final String planId;
  final String planName;
  final String? token;
  final bool canEdit;
  final Widget? trailing;
  final PlanTitleImageCache? cache;
  final Future<PlanTitleImageResult> Function()? load;
  final Future<PlanTitleImageWriteResult> Function()? applyStencil;
  final Future<PlanTitleImageWriteResult> Function(String filename, Uint8List bytes)?
  upload;
  final Future<PlanTitleImageWriteResult> Function()? remove;
  final Future<StencilPickResult> Function()? pickFile;

  const PlanTitleImageHeader({
    super.key,
    required this.planId,
    required this.planName,
    required this.token,
    required this.canEdit,
    this.trailing,
    this.cache,
    this.load,
    this.applyStencil,
    this.upload,
    this.remove,
    this.pickFile,
  });

  @override
  State<PlanTitleImageHeader> createState() => _PlanTitleImageHeaderState();
}

class _PlanTitleImageHeaderState extends State<PlanTitleImageHeader> {
  Uint8List? _bytes;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  PlanTitleImageCache get _cache => widget.cache ?? planTitleImageCache;

  @override
  void initState() {
    super.initState();
    if (_cache.has(widget.planId)) {
      _bytes = _cache.read(widget.planId);
      _loading = false;
      return;
    }
    _load();
  }

  @override
  void didUpdateWidget(PlanTitleImageHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.planId != widget.planId) _load();
  }

  void _applyCached() {
    _loading = false;
    _busy = false;
    _error = null;
    _bytes = _cache.read(widget.planId);
  }

  Future<void> _load({bool force = false}) async {
    if (!force && _cache.has(widget.planId)) {
      if (!mounted) return;
      setState(_applyCached);
      return;
    }
    final result = await (widget.load ??
        () => fetchPlanTitleImage(widget.token, widget.planId))();
    if (!mounted) return;
    if (result.status == 200 && result.bytes != null && result.bytes!.isNotEmpty) {
      _cache.write(widget.planId, result.bytes);
      setState(() {
        _loading = false;
        _busy = false;
        _error = null;
        _bytes = result.bytes;
      });
      return;
    }
    if (result.status == 404) _cache.write(widget.planId, null);
    setState(() {
      _loading = false;
      _busy = false;
      _bytes = null;
      _error = result.status == 404 ? null : result.error;
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _applyStencil() async {
    if (_busy || _loading) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await (widget.applyStencil ??
        () => applyPlanStencil(widget.token, widget.planId))();
    if (!mounted) return;
    if (result.status != 200) {
      setState(() => _busy = false);
      _snack(result.error ?? 'Could not use your stencil');
      return;
    }
    await _load(force: true);
  }

  Future<void> _upload() async {
    if (_busy || _loading) return;
    final picked = await (widget.pickFile ?? pickStencilImage)();
    if (!mounted || picked.cancelled) return;
    final file = picked.file;
    if (file == null) {
      _snack('Could not read that image');
      return;
    }
    final rejection = stencilUploadRejection(file.bytes);
    if (rejection != null) {
      _snack(rejection);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await (widget.upload ??
        (filename, bytes) => uploadPlanTitleImage(
          widget.token,
          widget.planId,
          filename,
          bytes,
        ))(stencilUploadName(file.filename), file.bytes);
    if (!mounted) return;
    if (result.status != 200) {
      setState(() => _busy = false);
      _snack(result.error ?? 'Could not upload the header image');
      return;
    }
    await _load(force: true);
  }

  Future<void> _remove() async {
    if (_busy || _loading) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await (widget.remove ??
        () => deletePlanTitleImage(widget.token, widget.planId))();
    if (!mounted) return;
    if (result.status != 204) {
      setState(() => _busy = false);
      _snack(result.error ?? 'Could not remove the header image');
      return;
    }
    _cache.write(widget.planId, null);
    setState(() {
      _busy = false;
      _bytes = null;
      _error = null;
    });
  }

  Widget _plainTitle() {
    return Row(
      children: [
        Expanded(
          child: Text(
            widget.planName,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
        ),
        if (widget.trailing != null) widget.trailing!,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loading || bytes == null)
          _plainTitle()
        else ...[
          _TitleBanner(name: widget.planName, bytes: bytes),
          if (widget.trailing != null)
            Align(alignment: Alignment.centerRight, child: widget.trailing!),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        if (widget.canEdit) ...[
          const SizedBox(height: 12),
          const Text(
            'Header image',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: (_busy || _loading) ? null : _applyStencil,
                child: const Text('Use my stencil'),
              ),
              OutlinedButton(
                onPressed: (_busy || _loading) ? null : _upload,
                child: const Text('Upload JPEG'),
              ),
              OutlinedButton(
                onPressed: (_busy || _loading) ? null : _remove,
                child: const Text('Remove'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _TitleBanner extends StatelessWidget {
  final String name;
  final Uint8List bytes;

  const _TitleBanner({required this.name, required this.bytes});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = (width / 3).clamp(96.0, 200.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: height,
            width: width,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.memory(
                  bytes,
                  key: const Key('plan-title-banner'),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (context, error, stack) =>
                      const ColoredBox(color: Color(0xFF263238)),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0x99000000)],
                      stops: [0.45, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 10,
                  child: Text(
                    name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      shadows: [
                        Shadow(
                          color: Color(0xCC000000),
                          blurRadius: 8,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
