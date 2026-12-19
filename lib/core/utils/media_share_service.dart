import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

class ShareMediaPayload {
  const ShareMediaPayload({
    required this.items,
    required this.title,
  });

  final List<Map<String, Object?>> items;
  final String title;

  Map<String, Object?> toMap() => {
        'items': items,
        'title': title,
      };
}

class MediaShareService {
  MediaShareService({
    this._channel = const MethodChannel('com.gab8mar.memories/media'),
  });

  final MethodChannel _channel;

  static String buildTitle(List<AssetEntity> assets) {
    if (assets.length == 1) {
      return assets.first.type == AssetType.video
          ? 'Compartir video'
          : 'Compartir foto';
    }
    return 'Compartir ${assets.length} elementos';
  }

  Future<ShareMediaPayload> buildSharePayload(List<AssetEntity> assets) async {
    final items = <Map<String, Object?>>[];
    for (final asset in assets) {
      final hasNumericId = int.tryParse(asset.id) != null;
      final fallbackPath = hasNumericId ? null : (await asset.file)?.path;
      items.add({
        'id': asset.id,
        'isVideo': asset.type == AssetType.video,
        'mimeType': asset.mimeType,
        'path': fallbackPath,
      });
    }
    return ShareMediaPayload(
      items: items,
      title: buildTitle(assets),
    );
  }

  Future<void> shareAssets(List<AssetEntity> assets) async {
    if (assets.isEmpty) return;
    final payload = await buildSharePayload(assets);
    await _channel.invokeMethod<bool>('shareMedia', payload.toMap());
  }
}

final mediaShareServiceProvider = Provider<MediaShareService>(
  (ref) => MediaShareService(),
);
