import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/user_stencil.dart';
import '../providers/user_provider.dart';
import '../utils/stencil_image.dart';
import '../utils/stencil_picker.dart';

/// Header stencil for the signed-in account. This is not stored on a plan.
class HeaderStencilSection extends StatelessWidget {
  const HeaderStencilSection({super.key});

  @override
  Widget build(BuildContext context) {
    final token = context.watch<UserProvider>().token;
    return HeaderStencilPanel(
      load: () => fetchUserStencil(token),
      upload: (filename, bytes) => uploadUserStencil(token, filename, bytes),
      remove: () => deleteUserStencil(token),
    );
  }
}

class HeaderStencilPanel extends StatefulWidget {
  final Future<StencilImageResult> Function() load;
  final Future<StencilWriteResult> Function(String filename, Uint8List bytes)
  upload;
  final Future<StencilWriteResult> Function() remove;
  final Future<StencilPickResult> Function()? pickFile;

  const HeaderStencilPanel({
    super.key,
    required this.load,
    required this.upload,
    required this.remove,
    this.pickFile,
  });

  @override
  State<HeaderStencilPanel> createState() => _HeaderStencilPanelState();
}

class _HeaderStencilPanelState extends State<HeaderStencilPanel> {
  Uint8List? _bytes;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final result = await widget.load();
    if (!mounted) return;
    if (result.status == 200 && result.bytes != null && result.bytes!.isNotEmpty) {
      setState(() {
        _loading = false;
        _busy = false;
        _error = null;
        _bytes = result.bytes;
      });
      return;
    }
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
    final result = await widget.upload(
      stencilUploadName(file.filename),
      file.bytes,
    );
    if (!mounted) return;
    if (result.status != 200) {
      setState(() => _busy = false);
      _snack(result.error ?? 'Could not upload the header stencil');
      return;
    }
    await _load();
  }

  Future<void> _remove() async {
    if (_busy || _loading) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.remove();
    if (!mounted) return;
    if (result.status != 204) {
      setState(() => _busy = false);
      _snack(result.error ?? 'Could not remove the header stencil');
      return;
    }
    setState(() {
      _busy = false;
      _bytes = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = _bytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Header stencil',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_loading)
          const SizedBox(
            height: 160,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (preview == null)
          const _StencilPlaceholder()
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              preview,
              key: const Key('header-stencil-preview'),
              height: 160,
              width: double.infinity,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (context, error, stack) {
                return const _StencilPlaceholder(
                  message: 'Could not preview this stencil',
                );
              },
            ),
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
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
    );
  }
}

class _StencilPlaceholder extends StatelessWidget {
  final String message;

  const _StencilPlaceholder({this.message = 'No header stencil'});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 160,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.image_outlined, size: 40),
          const SizedBox(height: 8),
          Text(message),
        ],
      ),
    );
  }
}
