import 'dart:convert';
import 'dart:typed_data';

import 'api_client.dart' as api;
import '../config/constants.dart';
import '../utils/logger.dart';

class StencilImageResult {
  final int status;
  final Uint8List? bytes;
  final String? error;

  const StencilImageResult({required this.status, this.bytes, this.error});
}

class StencilWriteResult {
  final int status;
  final String? error;

  const StencilWriteResult({required this.status, this.error});
}

String? stencilApiMessage(String body) {
  try {
    final data = json.decode(body);
    if (data is! Map) return null;
    final message = data['message'] ?? data['msg'];
    if (message is! String) return null;
    final text = message.trim();
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

Map<String, String>? _authHeaders(String? token) {
  if (token == null || token.isEmpty) return null;
  return {'Authorization': 'Bearer $token'};
}

/// GET /api/users/me/stencil. 404 means this account has no stencil.
Future<StencilImageResult> fetchUserStencil(String? token) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const StencilImageResult(
      status: 401,
      error: 'Sign in to manage your header stencil',
    );
  }
  try {
    final response = await api.get(
      Uri.parse('$backendBaseUrl$apiUserStencil'),
      headers: headers,
    );
    if (response.statusCode == 404) {
      return const StencilImageResult(status: 404);
    }
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      return StencilImageResult(
        status: response.statusCode,
        error: stencilApiMessage(response.body) ?? 'Could not load the header stencil',
      );
    }
    return StencilImageResult(status: 200, bytes: response.bodyBytes);
  } catch (e) {
    logger.e('Stencil load error: $e');
    return const StencilImageResult(
      status: 0,
      error: 'Could not load the header stencil',
    );
  }
}

/// POST /api/users/me/stencil. Multipart field name is file.
Future<StencilWriteResult> uploadUserStencil(
  String? token,
  String filename,
  Uint8List bytes,
) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const StencilWriteResult(
      status: 401,
      error: 'Sign in to manage your header stencil',
    );
  }
  try {
    final response = await api.postFile(
      Uri.parse('$backendBaseUrl$apiUserStencil'),
      headers: headers,
      filename: filename,
      bytes: bytes,
    );
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data is Map && data['hasStencil'] == true) {
        return const StencilWriteResult(status: 200);
      }
    }
    return StencilWriteResult(
      status: response.statusCode,
      error: stencilApiMessage(response.body) ?? 'Could not upload the header stencil',
    );
  } catch (e) {
    logger.e('Stencil upload error: $e');
    return const StencilWriteResult(
      status: 0,
      error: 'Could not upload the header stencil',
    );
  }
}

/// DELETE /api/users/me/stencil.
Future<StencilWriteResult> deleteUserStencil(String? token) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const StencilWriteResult(
      status: 401,
      error: 'Sign in to manage your header stencil',
    );
  }
  try {
    final response = await api.delete(
      Uri.parse('$backendBaseUrl$apiUserStencil'),
      headers: headers,
    );
    if (response.statusCode == 204) {
      return const StencilWriteResult(status: 204);
    }
    return StencilWriteResult(
      status: response.statusCode,
      error: stencilApiMessage(response.body) ?? 'Could not remove the header stencil',
    );
  } catch (e) {
    logger.e('Stencil delete error: $e');
    return const StencilWriteResult(
      status: 0,
      error: 'Could not remove the header stencil',
    );
  }
}
