import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/features/albums/data/albums_repository.dart';
import 'package:memories/features/albums/domain/album_summary.dart';

class AlbumsController extends AsyncNotifier<List<AlbumSummary>> {
  @override
  Future<List<AlbumSummary>> build() {
    return ref.read(albumsRepositoryProvider).fetchAlbums();
  }

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref.read(albumsRepositoryProvider).fetchAlbums(),
    );
  }
}

final albumsProvider =
    AsyncNotifierProvider<AlbumsController, List<AlbumSummary>>(
  AlbumsController.new,
);
