import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/features/albums/domain/album_summary.dart';
import 'package:memories/features/gallery/data/gallery_repository.dart';
import 'package:photo_manager/photo_manager.dart';

class AlbumsRepository {
  Future<List<AlbumSummary>> fetchAlbums() async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.common,
      filterOption: GalleryRepository.defaultFilter,
    );

    final folderPaths = paths.where((path) => !path.isAll).toList();
    final summaries = await Future.wait(
      folderPaths.map((path) async {
        final count = await path.assetCountAsync;
        if (count <= 0) return null;
        final covers = await path.getAssetListPaged(page: 0, size: 1);
        return AlbumSummary(
          path: path,
          assetCount: count,
          cover: covers.isEmpty ? null : covers.first,
        );
      }),
    );

    final nonEmpty = summaries.whereType<AlbumSummary>().toList();
    nonEmpty.sort((a, b) => b.assetCount.compareTo(a.assetCount));
    return nonEmpty;
  }
}

final albumsRepositoryProvider = Provider<AlbumsRepository>((ref) {
  return AlbumsRepository();
});
