import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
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
  static const _mediaChannel = MethodChannel('com.gab8mar.memories/media');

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

  Future<bool> requiresSystemDeletePrompt() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _mediaChannel.invokeMethod<bool>(
            'requiresSystemDeletePrompt',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> moveToTrash(AssetEntity asset) async {
    final moved = await moveManyToTrash([asset]);
    return moved > 0;
  }

  Future<int> moveManyToTrash(List<AssetEntity> assets) async {
    if (assets.isEmpty) return 0;
    final trashDir = await _getTrashDir();
    final staged = <String, ({String originalPath, File trashedFile})>{};
    final tsBase = DateTime.now().millisecondsSinceEpoch;

    var seq = 0;
    for (final asset in assets) {
      final file = await asset.file;
      if (file == null || !await file.exists()) continue;
      final baseName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : '${asset.id}.jpg';
      final trashedFile = File('${trashDir.path}/${tsBase}_${seq}_$baseName');
      seq++;
      await file.copy(trashedFile.path);
      staged[asset.id] = (
        originalPath: file.path,
        trashedFile: trashedFile,
      );
    }

    if (staged.isEmpty) return 0;

    try {
      final deletedIds = await PhotoManager.editor.deleteWithIds(
        staged.keys.toList(growable: false),
      );
      final deletedSet = deletedIds.toSet();
      final now = DateTime.now();

      for (final entry in staged.entries) {
        if (deletedSet.contains(entry.key)) {
          await _db.into(_db.trashItems).insert(
                TrashItemsCompanion.insert(
                  assetId: entry.key,
                  originalPath: entry.value.originalPath,
                  trashedPath: Value(entry.value.trashedFile.path),
                  deletedAt: now,
                ),
              );
        } else if (await entry.value.trashedFile.exists()) {
          await entry.value.trashedFile.delete();
        }
      }

      if (deletedIds.isNotEmpty) {
        await (_db.delete(_db.favorites)
              ..where((t) => t.assetId.isIn(deletedIds)))
            .go();
      }
      return deletedIds.length;
    } catch (_) {
      for (final entry in staged.values) {
        if (await entry.trashedFile.exists()) {
          await entry.trashedFile.delete();
        }
      }
      rethrow;
    }
  }

  Future<int> moveManyToAlbum(
    List<AssetEntity> assets,
    String targetAlbumName,
  ) async {
    if (assets.isEmpty) return 0;
    final cleanAlbum = targetAlbumName.trim();
    if (cleanAlbum.isEmpty) return 0;

    final copiedIds = <String>[];
    for (final asset in assets) {
      final file = await asset.file;
      if (file == null || !await file.exists()) continue;

      bool copied = false;
      try {
        copied = await _mediaChannel.invokeMethod<bool>('copyToAlbum', {
              'srcPath': file.path,
              'albumName': cleanAlbum,
            }) ??
            false;
      } catch (_) {
        copied = false;
      }

      if (!copied) {
        final name = file.uri.pathSegments.isNotEmpty
            ? file.uri.pathSegments.last
            : '${asset.id}.jpg';
        if (asset.type == AssetType.video || isVideoPath(file.path)) {
          await PhotoManager.editor.saveVideo(
            file,
            title: name,
            relativePath: 'Pictures/$cleanAlbum',
            creationDate: asset.createDateTime,
          );
        } else {
          await PhotoManager.editor.saveImageWithPath(
            file.path,
            title: name,
            relativePath: 'Pictures/$cleanAlbum',
            creationDate: asset.createDateTime,
          );
        }
      }
      copiedIds.add(asset.id);
    }

    if (copiedIds.isEmpty) return 0;
    final deletedIds = await PhotoManager.editor.deleteWithIds(copiedIds);
    return deletedIds.length;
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
