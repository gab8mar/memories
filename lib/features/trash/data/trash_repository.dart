import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/database/app_database.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

class TrashRepository {
  TrashRepository(
    this._db, {
    Future<Directory> Function()? supportDirProvider,
  }) : _supportDirProvider =
            supportDirProvider ?? getApplicationSupportDirectory;

  static const Duration retentionPeriod = Duration(days: 30);

  final AppDatabase _db;
  final Future<Directory> Function() _supportDirProvider;

  static int remainingDays(DateTime deletedAt, {DateTime? now}) {
    final elapsed = (now ?? DateTime.now()).difference(deletedAt).inDays;
    final left = retentionPeriod.inDays - elapsed;
    return left.clamp(0, retentionPeriod.inDays);
  }

  static bool isVideoPath(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.3gp') ||
        lower.endsWith('.avi');
  }

  Future<Directory> _getTrashDir() async {
    final base = await _supportDirProvider();
    final dir = Directory('${base.path}/trash');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Stream<List<TrashItem>> watchTrashItems() {
    return (_db.select(_db.trashItems)
          ..orderBy([(t) => OrderingTerm.desc(t.deletedAt)]))
        .watch();
  }

  Future<bool> moveToTrash(AssetEntity asset) async {
    final file = await asset.file;
    if (file == null || !await file.exists()) {
      return false;
    }

    final trashDir = await _getTrashDir();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final baseName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : '${asset.id}.jpg';
    final trashedFile = File('${trashDir.path}/${ts}_$baseName');

    await file.copy(trashedFile.path);

    try {
      final deletedIds = await PhotoManager.editor.deleteWithIds([asset.id]);
      if (deletedIds.isEmpty) {
        if (await trashedFile.exists()) {
          await trashedFile.delete();
        }
        return false;
      }

      await _db.into(_db.trashItems).insert(
            TrashItemsCompanion.insert(
              assetId: asset.id,
              originalPath: file.path,
              trashedPath: Value(trashedFile.path),
              deletedAt: DateTime.now(),
            ),
          );
      await (_db.delete(_db.favorites)
            ..where((t) => t.assetId.equals(asset.id)))
          .go();
      return true;
    } catch (_) {
      if (await trashedFile.exists()) {
        await trashedFile.delete();
      }
      rethrow;
    }
  }

  Future<bool> restoreItem(TrashItem item) async {
    final path = item.trashedPath;
    if (path == null || path.isEmpty) {
      await (_db.delete(_db.trashItems)..where((t) => t.id.equals(item.id)))
          .go();
      return false;
    }

    final file = File(path);
    if (!await file.exists()) {
      await (_db.delete(_db.trashItems)..where((t) => t.id.equals(item.id)))
          .go();
      return false;
    }

    final name = File(item.originalPath).uri.pathSegments.last;
    if (isVideoPath(item.originalPath)) {
      await PhotoManager.editor.saveVideo(
        file,
        title: name,
        creationDate: item.deletedAt,
      );
    } else {
      await PhotoManager.editor.saveImageWithPath(
        file.path,
        title: name,
        creationDate: item.deletedAt,
      );
    }

    await file.delete();
    await (_db.delete(_db.trashItems)..where((t) => t.id.equals(item.id)))
        .go();
    return true;
  }

  Future<void> deletePermanently(TrashItem item) async {
    final path = item.trashedPath;
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    }
    await (_db.delete(_db.trashItems)..where((t) => t.id.equals(item.id)))
        .go();
  }

  Future<void> emptyTrash() async {
    final all = await _db.select(_db.trashItems).get();
    for (final item in all) {
      final path = item.trashedPath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      }
    }
    await _db.delete(_db.trashItems).go();
  }

  Future<int> purgeExpired({
    Duration retention = retentionPeriod,
    DateTime? now,
  }) async {
    final cutoff = (now ?? DateTime.now()).subtract(retention);
    final expired = await (_db.select(_db.trashItems)
          ..where((t) => t.deletedAt.isSmallerThanValue(cutoff)))
        .get();
    if (expired.isEmpty) return 0;

    for (final item in expired) {
      final path = item.trashedPath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      }
    }
    return (_db.delete(_db.trashItems)
          ..where((t) => t.deletedAt.isSmallerThanValue(cutoff)))
        .go();
  }
}

final trashRepositoryProvider = Provider<TrashRepository>((ref) {
  return TrashRepository(ref.watch(appDatabaseProvider));
});
