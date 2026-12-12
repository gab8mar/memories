import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';

class GalleryRepository {
  static const int initialPageSize = 30;
  static const int defaultPageSize = 72;

  static final FilterOptionGroup defaultFilter = FilterOptionGroup(
    orders: [
      const OrderOption(
        type: OrderOptionType.createDate,
        asc: false,
      ),
    ],
  );

  Future<AssetPathEntity?> getAllMediaAlbum() async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      onlyAll: true,
      filterOption: defaultFilter,
    );
    if (paths.isEmpty) return null;
    return paths.first;
  }

  Future<List<AssetEntity>> fetchPage(
    AssetPathEntity album, {
    required int page,
    int pageSize = defaultPageSize,
  }) {
    return album.getAssetListPaged(page: page, size: pageSize);
  }

  Future<List<AssetEntity>> fetchRange(
    AssetPathEntity album, {
    required int start,
    required int end,
  }) {
    return album.getAssetListRange(start: start, end: end);
  }
}

final galleryRepositoryProvider = Provider<GalleryRepository>((ref) {
  return GalleryRepository();
});
