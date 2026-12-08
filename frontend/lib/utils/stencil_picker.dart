import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

class StencilPickedFile {
  final String filename;
  final Uint8List bytes;

  const StencilPickedFile({required this.filename, required this.bytes});
}

class StencilPickResult {
  final StencilPickedFile? file;
  final bool cancelled;

  const StencilPickResult.cancelled() : file = null, cancelled = true;

  const StencilPickResult.unreadable() : file = null, cancelled = false;

  const StencilPickResult.file(this.file) : cancelled = false;
}

/// Opens the image picker for one JPEG. Cancel returns [cancelled].
/// The bytes stay in memory. Nothing is copied into app storage.
Future<StencilPickResult> pickStencilImage() async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['jpg', 'jpeg'],
    withData: true,
    allowMultiple: false,
  );
  if (result == null || result.files.isEmpty) {
    return const StencilPickResult.cancelled();
  }
  final file = result.files.single;
  Uint8List? bytes = file.bytes;
  if ((bytes == null || bytes.isEmpty) && !kIsWeb) {
    try {
      final loaded = await file.xFile.readAsBytes();
      if (loaded.isNotEmpty) bytes = loaded;
    } catch (_) {
      bytes = null;
    }
  }
  if (bytes == null || bytes.isEmpty) {
    return const StencilPickResult.unreadable();
  }
  return StencilPickResult.file(
    StencilPickedFile(filename: file.name, bytes: bytes),
  );
}
