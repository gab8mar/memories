import 'package:flutter_test/flutter_test.dart';
import 'package:memories/features/search/domain/search_matcher.dart';

void main() {
  group('search_matcher', () {
    test('normalizes Spanish accents and casing', () {
      expect(normalizeSearchText('Cédula de Ciudadanía'), 'cedula de ciudadania');
    });

    test('matches cedula against OCR text and ML Kit document labels', () {
      expect(
        matchesSearchQuery(
          query: 'cedula',
          ocrText: 'REPÚBLICA DEL ECUADOR CÉDULA DE CIUDADANÍA',
          labels: 'Person',
          fileName: 'IMG_20261210.jpg',
          albumName: 'Camera',
          isVideo: false,
        ),
        isTrue,
      );

      expect(
        matchesSearchQuery(
          query: 'cédula',
          ocrText: '',
          labels: 'Document Paper Text',
          fileName: 'scan_01.jpg',
          albumName: 'WhatsApp Images',
          isVideo: false,
        ),
        isTrue,
      );
    });

    test('matches Spanish object queries against English ML Kit labels', () {
      expect(
        matchesSearchQuery(
          query: 'perro',
          ocrText: '',
          labels: 'Dog Pet Animal',
          fileName: 'IMG_001.jpg',
          albumName: 'Camera',
          isVideo: false,
        ),
        isTrue,
      );

      expect(
        matchesSearchQuery(
          query: 'factura',
          ocrText: 'TOTAL IVA 15% RUC 179001',
          labels: 'Receipt Paper',
          fileName: 'doc.jpg',
          albumName: 'Downloads',
          isVideo: false,
        ),
        isTrue,
      );

      expect(
        matchesSearchQuery(
          query: 'playa',
          ocrText: '',
          labels: 'Dog Food',
          fileName: 'IMG_002.jpg',
          albumName: 'Camera',
          isVideo: false,
        ),
        isFalse,
      );
    });
  });
}
