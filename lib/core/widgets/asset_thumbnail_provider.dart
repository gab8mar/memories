import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

class AssetThumbnailProvider extends ImageProvider<AssetThumbnailProvider> {
  const AssetThumbnailProvider({
    required this.entity,
    required this.sizePx,
    this.quality = 80,
  });

  final AssetEntity entity;
  final int sizePx;
  final int quality;

  @override
  Future<AssetThumbnailProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<AssetThumbnailProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    AssetThumbnailProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      debugLabel: 'AssetThumbnail(${key.entity.id}, ${key.sizePx})',
      informationCollector: () sync* {
        yield DiagnosticsProperty<String>('Asset ID', key.entity.id);
        yield IntProperty('Size px', key.sizePx);
      },
    );
  }

  Future<ui.Codec> _loadAsync(
    AssetThumbnailProvider key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await key.entity.thumbnailDataWithSize(
      ThumbnailSize.square(key.sizePx),
      quality: key.quality,
    );
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Empty thumbnail for asset ${key.entity.id}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AssetThumbnailProvider &&
        other.entity.id == entity.id &&
        other.sizePx == sizePx &&
        other.quality == quality;
  }

  @override
  int get hashCode => Object.hash(entity.id, sizePx, quality);
}
