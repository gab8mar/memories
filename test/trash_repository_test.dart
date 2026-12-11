import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memories/core/database/app_database.dart';
import 'package:memories/features/trash/data/trash_repository.dart';

void main() {
  test('TrashRepository purges items older than 30 days and keeps recent ones',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('memories_trash_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TrashRepository(
      db,
      supportDirProvider: () async => tempDir,
    );

    final now = DateTime(2026, 12, 10, 12, 0);
    final expiredFile = File('${tempDir.path}/old.jpg')
      ..writeAsBytesSync([1, 2, 3]);
    final recentFile = File('${tempDir.path}/recent.jpg')
      ..writeAsBytesSync([4, 5, 6]);

    await db.into(db.trashItems).insert(
          TrashItemsCompanion.insert(
            assetId: 'old-1',
            originalPath: '/DCIM/old.jpg',
            deletedAt: now.subtract(const Duration(days: 31)),
          ),
        );
    await db.into(db.trashItems).insert(
          TrashItemsCompanion.insert(
            assetId: 'recent-1',
            originalPath: '/DCIM/recent.jpg',
            deletedAt: now.subtract(const Duration(days: 5)),
          ),
        );

    final rows = await db.select(db.trashItems).get();
    for (final row in rows) {
      final path = row.assetId == 'old-1' ? expiredFile.path : recentFile.path;
      await (db.update(db.trashItems)..where((t) => t.id.equals(row.id)))
          .write(TrashItemsCompanion(trashedPath: Value(path)));
    }

    final purged = await repo.purgeExpired(now: now);
    expect(purged, 1);
    expect(await expiredFile.exists(), isFalse);
    expect(await recentFile.exists(), isTrue);

    final remaining = await db.select(db.trashItems).get();
    expect(remaining, hasLength(1));
    expect(remaining.first.assetId, 'recent-1');
    expect(TrashRepository.remainingDays(remaining.first.deletedAt, now: now),
        25);
  });
}
