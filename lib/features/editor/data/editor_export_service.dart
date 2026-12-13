import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/utils/rust_bridge_init.dart';
import 'package:memories/features/editor/domain/edit_state.dart';
import 'package:memories/src/rust/api/image_editor.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

class EditorExportService {
  static const _mediaChannel = MethodChannel('com.gab8mar.memories/media');

  Future<AssetEntity?> exportEdited({
    required AssetEntity asset,
    required File inputFile,
    File? originalFile,
    required PhotoEditState editState,
    required bool overwriteOriginal,
  }) async {
    final sourceForOriginal = originalFile ?? inputFile;
    final tempDir = await getTemporaryDirectory();
    final ext = inputFile.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    final ts = DateTime.now().millisecondsSinceEpoch;
    final tempOutPath = '${tempDir.path}/memories_edit_$ts.$ext';

    try {
      await ensureRustInitialized();
      await processAndExportImage(
        inputPath: inputFile.path,
        outputPath: tempOutPath,
        params: EditParams(
          brightness: editState.brightness,
          contrast: editState.contrast,
          exposure: editState.exposure,
          sharpness: editState.sharpness,
          rotationQuarters: editState.rotationQuarters,
          straightenDegrees: editState.straightenDegrees,
          cropX: editState.cropRect.left,
          cropY: editState.cropRect.top,
          cropW: editState.cropRect.width,
          cropH: editState.cropRect.height,
          quality: 92,
        ),
      );

      if (ext == 'jpg') {
        await _mediaChannel.invokeMethod<bool>('copyExif', {
          'srcPath': sourceForOriginal.path,
          'dstPath': tempOutPath,
        });
      }

      if (overwriteOriginal) {
        final overwritten =
            await _mediaChannel.invokeMethod<bool>('overwriteFile', {
                  'srcPath': tempOutPath,
                  'targetPath': sourceForOriginal.path,
                }) ??
                false;
        if (overwritten) {
          return asset;
        }
        // Fallback when Scoped Storage blocks direct overwrite on Android 11+.
        final saved = await _saveImageSafely(
          tempOutPath: tempOutPath,
          title: asset.title ?? 'IMG_edited_$ts.$ext',
          relativePath: asset.relativePath,
          creationDate: asset.createDateTime,
        );
        await PhotoManager.editor.deleteWithIds([asset.id]);
        return saved;
      }

      final baseTitle = _buildEditedTitle(asset.title, ts, ext);
      return await _saveImageSafely(
        tempOutPath: tempOutPath,
        title: baseTitle,
        relativePath: asset.relativePath,
        creationDate: asset.createDateTime,
      );
    } finally {
      final tempFile = File(tempOutPath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
    }
  }

  String _sanitizeRelativePath(String? raw) {
    final trimmed = (raw ?? '').trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final lower = trimmed.toLowerCase();
    if (lower == 'dcim' ||
        lower.startsWith('dcim/') ||
        lower == 'pictures' ||
        lower.startsWith('pictures/')) {
      return trimmed;
    }
    return 'Pictures/Memories';
  }

  Future<AssetEntity> _saveImageSafely({
    required String tempOutPath,
    required String title,
    required String? relativePath,
    required DateTime creationDate,
  }) async {
    final safeRel = _sanitizeRelativePath(relativePath);
    try {
      final saved = await PhotoManager.editor.saveImageWithPath(
        tempOutPath,
        title: title,
        relativePath: safeRel,
        creationDate: creationDate,
      );
      return saved;
    } catch (_) {
      // Fallback for Android Scoped Storage relativePath restrictions or MediaStore quirks.
    }

    final bytes = await File(tempOutPath).readAsBytes();
    try {
      return await PhotoManager.editor.saveImage(
        bytes,
        filename: title,
        title: title,
        relativePath: 'Pictures/Memories',
      );
    } catch (_) {
      // Final fallback letting MediaStore pick default Pictures directory.
    }

    return await PhotoManager.editor.saveImage(
      bytes,
      filename: title,
      title: title,
    );
  }

  String _buildEditedTitle(String? originalTitle, int ts, String ext) {
    final raw = (originalTitle ?? 'IMG').trim();
    final dot = raw.lastIndexOf('.');
    final stem = dot > 0 ? raw.substring(0, dot) : raw;
    final cleanStem = stem.isEmpty ? 'IMG' : stem;
    return '${cleanStem}_edited_$ts.$ext';
  }
}

final editorExportServiceProvider = Provider<EditorExportService>((ref) {
  return EditorExportService();
});
