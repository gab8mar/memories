import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memories/core/database/app_database.dart';
import 'package:memories/features/favorites/data/favorites_repository.dart';

void main() {
  test('FavoritesRepository toggles favorites and emits stream updates', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = FavoritesRepository(db);

    final emissions = <Set<String>>[];
    final sub = repo.watchFavoriteIds().listen(emissions.add);
    addTearDown(sub.cancel);

    final added = await repo.toggleFavorite('asset-42');
    expect(added, isTrue);

    await pumpEventQueue();
    expect(emissions.last, {'asset-42'});

    final removed = await repo.toggleFavorite('asset-42');
    expect(removed, isFalse);

    await pumpEventQueue();
    expect(emissions.last, isEmpty);
  });
}
