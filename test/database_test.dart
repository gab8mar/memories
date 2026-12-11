import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memories/core/database/app_database.dart';

void main() {
  test('AppDatabase inserts and reads favorites and trash items', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final now = DateTime.utc(2026, 12, 10, 20, 0);
    await db.into(db.favorites).insert(
          FavoritesCompanion.insert(assetId: 'asset-1'),
        );
    final favs = await db.select(db.favorites).get();
    expect(favs, hasLength(1));
    expect(favs.first.assetId, 'asset-1');

    await db.into(db.trashItems).insert(
          TrashItemsCompanion.insert(
            assetId: 'asset-2',
            originalPath: '/storage/emulated/0/DCIM/IMG_001.jpg',
            deletedAt: now,
          ),
        );
    final trashed = await db.select(db.trashItems).get();
    expect(trashed, hasLength(1));
    expect(trashed.first.assetId, 'asset-2');
    expect(trashed.first.deletedAt.toUtc(), now);
  });
}
