import 'package:photo_manager/photo_manager.dart';

class AlbumSummary {
  const AlbumSummary({
    required this.path,
    required this.assetCount,
    required this.cover,
  });

  final AssetPathEntity path;
  final int assetCount;
  final AssetEntity? cover;
}
