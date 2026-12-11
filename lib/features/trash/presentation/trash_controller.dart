import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/database/app_database.dart';
import 'package:memories/features/trash/data/trash_repository.dart';

final trashItemsProvider = StreamProvider<List<TrashItem>>((ref) {
  return ref.watch(trashRepositoryProvider).watchTrashItems();
});
