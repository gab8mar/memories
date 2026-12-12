import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/features/favorites/data/favorites_repository.dart';
import 'package:photo_manager/photo_manager.dart';

final favoriteIdsProvider = StreamProvider<Set<String>>((ref) {
  return ref.watch(favoritesRepositoryProvider).watchFavoriteIds();
});

final favoriteAssetsProvider = FutureProvider<List<AssetEntity>>((ref) async {
  final ids = await ref.watch(favoriteIdsProvider.future);
  if (ids.isEmpty) return const [];

  final idList = ids.toList(growable: false);
  final resolved = <AssetEntity>[];

  const batchSize = 24;
  for (var i = 0; i < idList.length; i += batchSize) {
    final end = i + batchSize < idList.length ? i + batchSize : idList.length;
    final chunk = idList.sublist(i, end);
    final results = await Future.wait(
      chunk.map((id) async {
        try {
          return await AssetEntity.fromId(id);
        } catch (_) {
          return null;
        }
      }),
    );
    for (final entity in results) {
      if (entity != null) {
        resolved.add(entity);
      }
    }
  }

  resolved.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
  return resolved;
});
