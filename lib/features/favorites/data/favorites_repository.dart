import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/database/app_database.dart';

class FavoritesRepository {
  FavoritesRepository(this._db);

  final AppDatabase _db;

  Stream<Set<String>> watchFavoriteIds() {
    return _db.select(_db.favorites).watch().map(
          (rows) => rows.map((row) => row.assetId).toSet(),
        );
  }

  Future<bool> toggleFavorite(String assetId) async {
    final existing = await (_db.select(_db.favorites)
          ..where((t) => t.assetId.equals(assetId)))
        .getSingleOrNull();
    if (existing != null) {
      await (_db.delete(_db.favorites)
            ..where((t) => t.assetId.equals(assetId)))
          .go();
      return false;
    }
    await _db.into(_db.favorites).insert(
          FavoritesCompanion.insert(assetId: assetId),
          mode: InsertMode.insertOrIgnore,
        );
    return true;
  }

  Future<void> removeFavorite(String assetId) async {
    await (_db.delete(_db.favorites)
          ..where((t) => t.assetId.equals(assetId)))
        .go();
  }
}

final favoritesRepositoryProvider = Provider<FavoritesRepository>((ref) {
  return FavoritesRepository(ref.watch(appDatabaseProvider));
});
