import 'dart:convert';
import 'dart:typed_data';

import '../config/constants.dart';
import '../utils/logger.dart';
import 'api_client.dart' as api;

class PlanTitleImageResult {
  final int status;
  final Uint8List? bytes;
  final String? error;

  const PlanTitleImageResult({required this.status, this.bytes, this.error});
}

class PlanTitleImageWriteResult {
  final int status;
  final String? error;

  const PlanTitleImageWriteResult({required this.status, this.error});
}

String? planTitleImageMessage(String body) {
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

Uri _uri(String planId) {
  final path = apiPlanTitleImage.replaceAll('{planId}', planId);
  return Uri.parse('$backendBaseUrl$path');
}

Map<String, String>? _authHeaders(String? token) {
  if (token == null || token.isEmpty) return null;
  return {'Authorization': 'Bearer $token'};
}

/// GET /api/plans/:planId/title-image. 404 means this plan has no banner.
Future<PlanTitleImageResult> fetchPlanTitleImage(
  String? token,
  String planId,
) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const PlanTitleImageResult(status: 401, error: 'Sign in to continue');
  }
  try {
    final response = await api.get(_uri(planId), headers: headers);
    if (response.statusCode == 404) {
      return const PlanTitleImageResult(status: 404);
    }
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      return PlanTitleImageResult(
        status: response.statusCode,
        error: planTitleImageMessage(response.body) ?? 'Could not load the header image',
      );
    }
    return PlanTitleImageResult(status: 200, bytes: response.bodyBytes);
  } catch (e) {
    logger.e('Title image load error: $e');
    return const PlanTitleImageResult(
      status: 0,
      error: 'Could not load the header image',
    );
  }
}

/// POST /api/plans/:planId/title-image with { useStencil: true }.
Future<PlanTitleImageWriteResult> applyPlanStencil(
  String? token,
  String planId,
) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const PlanTitleImageWriteResult(
      status: 401,
      error: 'Sign in to continue',
    );
  }
  try {
    final response = await api.post(
      _uri(planId),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: json.encode({'useStencil': true}),
    );
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data is Map && data['hasTitleImage'] == true) {
        return const PlanTitleImageWriteResult(status: 200);
      }
    }
    return PlanTitleImageWriteResult(
      status: response.statusCode,
      error: planTitleImageMessage(response.body) ?? 'Could not use your stencil',
    );
  } catch (e) {
    logger.e('Title image stencil error: $e');
    return const PlanTitleImageWriteResult(
      status: 0,
      error: 'Could not use your stencil',
    );
  }
}

/// POST /api/plans/:planId/title-image. Multipart field name is file.
Future<PlanTitleImageWriteResult> uploadPlanTitleImage(
  String? token,
  String planId,
  String filename,
  Uint8List bytes,
) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const PlanTitleImageWriteResult(
      status: 401,
      error: 'Sign in to continue',
    );
  }
  try {
    final response = await api.postFile(
      _uri(planId),
      headers: headers,
      filename: filename,
      bytes: bytes,
    );
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data is Map && data['hasTitleImage'] == true) {
        return const PlanTitleImageWriteResult(status: 200);
      }
    }
    return PlanTitleImageWriteResult(
      status: response.statusCode,
      error: planTitleImageMessage(response.body) ?? 'Could not upload the header image',
    );
  } catch (e) {
    logger.e('Title image upload error: $e');
    return const PlanTitleImageWriteResult(
      status: 0,
      error: 'Could not upload the header image',
    );
  }
}

/// DELETE /api/plans/:planId/title-image.
Future<PlanTitleImageWriteResult> deletePlanTitleImage(
  String? token,
  String planId,
) async {
  final headers = _authHeaders(token);
  if (headers == null) {
    return const PlanTitleImageWriteResult(
      status: 401,
      error: 'Sign in to continue',
    );
  }
  try {
    final response = await api.delete(_uri(planId), headers: headers);
    if (response.statusCode == 204) {
      return const PlanTitleImageWriteResult(status: 204);
    }
    return PlanTitleImageWriteResult(
      status: response.statusCode,
      error: planTitleImageMessage(response.body) ?? 'Could not remove the header image',
    );
  } catch (e) {
    logger.e('Title image delete error: $e');
    return const PlanTitleImageWriteResult(
      status: 0,
      error: 'Could not remove the header image',
    );
  }
}
