const List<String> _monthsShort = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

DateTime dayKey(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

String formatDayHeader(DateTime date, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final targetDay = dayKey(date);
  final today = dayKey(reference);
  final yesterday = today.subtract(const Duration(days: 1));

  if (targetDay == today) return 'Hoy';
  if (targetDay == yesterday) return 'Ayer';

  final month = _monthsShort[date.month - 1];
  if (date.year == reference.year) {
    return '${date.day} $month';
  }
  return '${date.day} $month ${date.year}';
}

String formatVideoDuration(Duration duration) {
  final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final secStr = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    final minStr = minutes.toString().padLeft(2, '0');
    return '$hours:$minStr:$secStr';
  }
  return '$minutes:$secStr';
}
