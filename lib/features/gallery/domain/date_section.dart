import 'package:memories/core/utils/date_formatters.dart';

class DateSection<T> {
  const DateSection({
    required this.day,
    required this.title,
    required this.items,
  });

  final DateTime day;
  final String title;
  final List<T> items;
}

List<DateSection<T>> groupByDay<T>(
  List<T> items,
  DateTime Function(T item) getDate, {
  DateTime? now,
}) {
  if (items.isEmpty) return const [];
  final reference = now ?? DateTime.now();
  final buckets = <DateTime, List<T>>{};

  for (final item in items) {
    final key = dayKey(getDate(item));
    (buckets[key] ??= <T>[]).add(item);
  }

  final sortedDays = buckets.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final day in sortedDays)
      DateSection<T>(
        day: day,
        title: formatDayHeader(day, now: reference),
        items: buckets[day]!,
      ),
  ];
}
