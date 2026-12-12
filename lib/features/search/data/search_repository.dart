import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/database/app_database.dart';
import 'package:photo_manager/photo_manager.dart';

class SearchRepository {
  SearchRepository(this._db);

  static const _searchChannel = MethodChannel('com.gab8mar.memories/search');
  final AppDatabase _db;

  Future<Map<String, MediaSearchIndexData>> loadAllIndexEntries() async {
    final rows = await _db.select(_db.mediaSearchIndex).get();
    return {for (final row in rows) row.assetId: row};
  }

  Future<MediaSearchIndexData?> indexAsset(AssetEntity asset) async {
    final modifiedAt = asset.modifiedDateTime.millisecondsSinceEpoch;
    final existing = await (_db.select(_db.mediaSearchIndex)
          ..where((t) => t.assetId.equals(asset.id)))
        .getSingleOrNull();
    if (existing != null && existing.modifiedAt == modifiedAt) {
      return existing;
    }

    var ocrText = '';
    var labelsText = '';

    if (asset.type == AssetType.image) {
      try {
        final file = await asset.file;
        if (file != null && await file.exists()) {
          final res = await _searchChannel.invokeMapMethod<String, dynamic>(
            'analyzeImage',
            {'path': file.path},
          );
          if (res != null) {
            ocrText = (res['ocrText'] as String? ?? '').trim();
            final rawLabels = res['labels'] as List<dynamic>? ?? const [];
            labelsText = rawLabels.whereType<String>().join(' ');
          }
        }
      } catch (_) {
        // Keep metadata-only entry if ML Kit fails for a corrupted file.
      }
    }

    final companion = MediaSearchIndexCompanion.insert(
      assetId: asset.id,
      ocrText: Value(ocrText),
      labels: Value(labelsText),
      fileName: Value(asset.title ?? ''),
      albumName: Value(asset.relativePath ?? ''),
      modifiedAt: Value(modifiedAt),
      indexedAt: Value(DateTime.now()),
    );
    await _db.into(_db.mediaSearchIndex).insertOnConflictUpdate(companion);

    return MediaSearchIndexData(
      assetId: asset.id,
      ocrText: ocrText,
      labels: labelsText,
      fileName: asset.title ?? '',
      albumName: asset.relativePath ?? '',
      modifiedAt: modifiedAt,
      indexedAt: DateTime.now(),
    );
  }
}

final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  return SearchRepository(ref.watch(appDatabaseProvider));
});
