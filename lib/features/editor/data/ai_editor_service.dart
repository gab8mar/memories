import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class AiEditResult {
  const AiEditResult({
    required this.bytes,
    required this.extension,
  });

  final Uint8List bytes;
  final String extension;
}

class AiEditorService {
  static const String _apiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const String _placeholderKey =
      'PON_AQUI_TU_NUEVA_API_KEY_QUE_GENERASTE_EN_GOOGLE_AI_STUDIO';
  static const String _model = 'gemini-2.5-flash-image';

  Future<AiEditResult> processImage({
    required File imageFile,
    required String prompt,
  }) async {
    if (_apiKey.isEmpty || _apiKey == _placeholderKey) {
      throw const HttpException(
        'La función de IA no está configurada en esta compilación.',
      );
    }

    final imageBytes = await imageFile.readAsBytes();
    final mimeType = _detectMimeType(imageFile.path);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);

    try {
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/$_model:generateContent',
      );

      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 20));
      request.headers.contentType = ContentType.json;
      request.headers.set('x-goog-api-key', _apiKey);

      final payload = jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {
                  'mime_type': mimeType,
                  'data': base64Encode(imageBytes),
                },
              },
            ],
          },
        ],
        'generationConfig': {
          'responseModalities': ['IMAGE', 'TEXT'],
        },
      });

      request.add(utf8.encode(payload));

      final response = await request.close().timeout(
        const Duration(seconds: 60),
      );
      final responseBody = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 60));

      final decoded = _tryDecodeJson(responseBody);

      if (response.statusCode != HttpStatus.ok) {
        final apiMessage = _extractApiErrorMessage(decoded);
        throw HttpException(
          apiMessage ?? 'Error del servicio de IA (HTTP ${response.statusCode}).',
        );
      }

      final imagePart = _extractFirstImagePart(decoded);
      if (imagePart == null) {
        throw const HttpException('La IA no devolvió una imagen editada.');
      }

      return imagePart;
    } on TimeoutException {
      throw const HttpException(
        'La solicitud de IA tardó demasiado. Intenta de nuevo.',
      );
    } finally {
      client.close(force: true);
    }
  }

  String _detectMimeType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  Map<String, dynamic>? _tryDecodeJson(String raw) {
    try {
      final value = jsonDecode(raw);
      return value is Map<String, dynamic> ? value : null;
    } catch (_) {
      return null;
    }
  }

  String? _extractApiErrorMessage(Map<String, dynamic>? decoded) {
    final error = decoded?['error'];
    if (error is Map<String, dynamic>) {
      final message = error['message'];
      if (message is String && message.trim().isNotEmpty) {
        return message.replaceAll(_apiKey, '***').trim();
      }
    }
    return null;
  }

  AiEditResult? _extractFirstImagePart(Map<String, dynamic>? decoded) {
    final candidates = decoded?['candidates'];
    if (candidates is! List || candidates.isEmpty) return null;

    final firstCandidate = candidates.first;
    if (firstCandidate is! Map<String, dynamic>) return null;

    final content = firstCandidate['content'];
    if (content is! Map<String, dynamic>) return null;

    final parts = content['parts'];
    if (parts is! List) return null;

    for (final part in parts) {
      if (part is! Map<String, dynamic>) continue;
      final inlineData = part['inlineData'] ?? part['inline_data'];
      if (inlineData is! Map<String, dynamic>) continue;

      final data = inlineData['data'];
      if (data is! String || data.isEmpty) continue;

      final mimeType =
          (inlineData['mimeType'] ?? inlineData['mime_type'] ?? 'image/jpeg')
              .toString()
              .toLowerCase();
      final extension = mimeType.contains('png') ? 'png' : 'jpg';

      return AiEditResult(
        bytes: base64Decode(data),
        extension: extension,
      );
    }
    return null;
  }
}
