import 'dart:io';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class AiEditorService {
  static final String _apiKey = dotenv.env['GEMINI_API_KEY'] ?? '';

  final GenerativeModel _model = GenerativeModel(
    model: 'gemini-1.5-flash',
    apiKey: _apiKey,
  );

  Future<List<int>> processImage({
    required File imageFile,
    required String prompt,
  }) async {
    if (_apiKey.isEmpty || _apiKey == 'PON_AQUI_TU_NUEVA_API_KEY_QUE_GENERASTE_EN_GOOGLE_AI_STUDIO') {
      throw Exception('API Key no configurada. Edita el archivo .env');
    }

    final imageBytes = await imageFile.readAsBytes();

    final content = [
      Content.multi([
        TextPart(prompt),
        DataPart('image/jpeg', imageBytes),
      ])
    ];

    final response = await _model.generateContent(content);

    return response.candidates.first.content.parts.first is DataPart
        ? (response.candidates.first.content.parts.first as DataPart).bytes
        : throw Exception('No se pudo procesar la imagen con IA');
  }
}
