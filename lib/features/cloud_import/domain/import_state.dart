enum ImportSource {
  picker,
  share,
  takeout;

  static ImportSource fromString(String? raw) {
    switch (raw) {
      case 'share':
        return ImportSource.share;
      case 'takeout':
        return ImportSource.takeout;
      case 'picker':
      default:
        return ImportSource.picker;
    }
  }
}

enum ImportStatus {
  idle,
  picking,
  importing,
  completed,
  error,
}

class ImportSummary {
  const ImportSummary({
    required this.imported,
    required this.skipped,
    required this.failed,
    required this.total,
    required this.cancelled,
    required this.empty,
  });

  final int imported;
  final int skipped;
  final int failed;
  final int total;
  final bool cancelled;
  final bool empty;

  factory ImportSummary.fromMap(Map<Object?, Object?> map) {
    return ImportSummary(
      imported: (map['imported'] as num?)?.toInt() ?? 0,
      skipped: (map['skipped'] as num?)?.toInt() ?? 0,
      failed: (map['failed'] as num?)?.toInt() ?? 0,
      total: (map['total'] as num?)?.toInt() ?? 0,
      cancelled: map['cancelled'] as bool? ?? false,
      empty: map['empty'] as bool? ?? false,
    );
  }
}

class ImportProgressEvent {
  const ImportProgressEvent({
    required this.source,
    required this.processed,
    required this.total,
    required this.imported,
    required this.skipped,
    required this.failed,
    required this.currentName,
  });

  final ImportSource source;
  final int processed;
  final int total;
  final int imported;
  final int skipped;
  final int failed;
  final String currentName;

  factory ImportProgressEvent.fromMap(Map<Object?, Object?> map) {
    return ImportProgressEvent(
      source: ImportSource.fromString(map['source'] as String?),
      processed: (map['processed'] as num?)?.toInt() ?? 0,
      total: (map['total'] as num?)?.toInt() ?? 0,
      imported: (map['imported'] as num?)?.toInt() ?? 0,
      skipped: (map['skipped'] as num?)?.toInt() ?? 0,
      failed: (map['failed'] as num?)?.toInt() ?? 0,
      currentName: (map['currentName'] as String?) ?? '',
    );
  }
}

class CloudImportState {
  const CloudImportState({
    this.status = ImportStatus.idle,
    this.source = ImportSource.picker,
    this.processed = 0,
    this.total = 0,
    this.imported = 0,
    this.skipped = 0,
    this.failed = 0,
    this.cancelled = false,
    this.empty = false,
    this.currentName = '',
    this.errorMessage,
  });

  final ImportStatus status;
  final ImportSource source;
  final int processed;
  final int total;
  final int imported;
  final int skipped;
  final int failed;
  final bool cancelled;
  final bool empty;
  final String currentName;
  final String? errorMessage;

  double? get progress {
    if (total <= 0) return null;
    return (processed / total).clamp(0.0, 1.0);
  }

  CloudImportState copyWith({
    ImportStatus? status,
    ImportSource? source,
    int? processed,
    int? total,
    int? imported,
    int? skipped,
    int? failed,
    bool? cancelled,
    bool? empty,
    String? currentName,
    String? errorMessage,
    bool clearError = false,
  }) {
    return CloudImportState(
      status: status ?? this.status,
      source: source ?? this.source,
      processed: processed ?? this.processed,
      total: total ?? this.total,
      imported: imported ?? this.imported,
      skipped: skipped ?? this.skipped,
      failed: failed ?? this.failed,
      cancelled: cancelled ?? this.cancelled,
      empty: empty ?? this.empty,
      currentName: currentName ?? this.currentName,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
