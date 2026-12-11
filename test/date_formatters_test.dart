import 'package:flutter_test/flutter_test.dart';
import 'package:memories/core/utils/date_formatters.dart';
import 'package:memories/features/gallery/domain/date_section.dart';

void main() {
  final referenceNow = DateTime(2026, 12, 10, 20, 30);

  group('formatDayHeader', () {
    test('formats Hoy, Ayer, same year and previous year', () {
      expect(
        formatDayHeader(DateTime(2026, 12, 10, 8, 0), now: referenceNow),
        'Hoy',
      );
      expect(
        formatDayHeader(DateTime(2026, 12, 9, 23, 59), now: referenceNow),
        'Ayer',
      );
      expect(
        formatDayHeader(DateTime(2026, 12, 5, 14, 0), now: referenceNow),
        '5 dic',
      );
      expect(
        formatDayHeader(DateTime(2025, 1, 15, 10, 0), now: referenceNow),
        '15 ene 2025',
      );
    });
  });

  group('formatVideoDuration', () {
    test('formats seconds, minutes and hours', () {
      expect(formatVideoDuration(const Duration(seconds: 5)), '0:05');
      expect(formatVideoDuration(const Duration(minutes: 1, seconds: 23)), '1:23');
      expect(
        formatVideoDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  group('groupByDay', () {
    test('groups items into descending date sections', () {
      final items = [
        DateTime(2026, 12, 9, 10, 0),
        DateTime(2026, 12, 10, 18, 0),
        DateTime(2026, 12, 10, 9, 0),
        DateTime(2025, 11, 1, 12, 0),
      ];

      final sections = groupByDay(items, (dt) => dt, now: referenceNow);

      expect(sections, hasLength(3));
      expect(sections[0].title, 'Hoy');
      expect(sections[0].items, hasLength(2));
      expect(sections[1].title, 'Ayer');
      expect(sections[1].items, hasLength(1));
      expect(sections[2].title, '1 nov 2025');
      expect(sections[2].items, hasLength(1));
    });
  });
}
