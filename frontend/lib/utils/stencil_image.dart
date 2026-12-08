import 'dart:typed_data';

const int stencilMaxBytes = 2 * 1024 * 1024;

const String stencilTypeMessage = 'Only JPEG images can be uploaded';
const String stencilSizeMessage = 'JPEG must be 2 MB or smaller';

bool isJpegBytes(List<int> bytes) {
  return bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff;
}

/// Null when these bytes can be posted. Otherwise the message to show.
String? stencilUploadRejection(Uint8List bytes) {
  if (!isJpegBytes(bytes)) return stencilTypeMessage;
  if (bytes.length > stencilMaxBytes) return stencilSizeMessage;
  return null;
}

String stencilUploadName(String filename) {
  final normalized = filename.replaceAll('\\', '/');
  final base = normalized.split('/').last.trim();
  final lower = base.toLowerCase();
  if (base.isNotEmpty &&
      (lower.endsWith('.jpg') || lower.endsWith('.jpeg'))) {
    return base;
  }
  return 'stencil.jpg';
}
