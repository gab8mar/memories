import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'app_database.g.dart';

class Favorites extends Table {
  TextColumn get assetId => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {assetId};
}

class TrashItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get assetId => text()();
  TextColumn get originalPath => text()();
  TextColumn get trashedPath => text().nullable()();
  DateTimeColumn get deletedAt => dateTime()();
}

class MediaSearchIndex extends Table {
  TextColumn get assetId => text()();
  TextColumn get ocrText => text().withDefault(const Constant(''))();
  TextColumn get labels => text().withDefault(const Constant(''))();
  TextColumn get fileName => text().withDefault(const Constant(''))();
  TextColumn get albumName => text().withDefault(const Constant(''))();
  IntColumn get modifiedAt => integer().withDefault(const Constant(0))();
  DateTimeColumn get indexedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {assetId};
}

@DriftDatabase(tables: [Favorites, TrashItems, MediaSearchIndex])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'memories'));

  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(mediaSearchIndex);
          }
        },
      );
}

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
