import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/utils/media_share_service.dart';
import 'package:memories/core/widgets/memories_dialog.dart';
import 'package:memories/core/widgets/selection_action_bar.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/favorites/data/favorites_repository.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/trash/data/trash_repository.dart';
import 'package:photo_manager/photo_manager.dart';

bool _isSharingBatch = false;

Future<void> shareAssetsBatch({
  required BuildContext context,
  required WidgetRef ref,
  required List<AssetEntity> selected,
  VoidCallback? onCompleted,
}) async {
  if (selected.isEmpty || _isSharingBatch) return;
  _isSharingBatch = true;
  try {
    await ref.read(mediaShareServiceProvider).shareAssets(selected);
    onCompleted?.call();
  } catch (e) {
    if (context.mounted) {
      await showMemoriesDialog<void>(
        context: context,
        title: 'No se pudo compartir',
        message: friendlyErrorMessage(
          e,
          fallback: 'No se pudieron compartir los elementos seleccionados.',
        ),
        actions: [
          MemoriesDialogAction(
            label: 'Aceptar',
            isPrimary: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }
  } finally {
    _isSharingBatch = false;
  }
}

Future<void> toggleFavoritesBatch({
  required WidgetRef ref,
  required List<AssetEntity> selected,
  required Set<String> favoriteIds,
}) async {
  if (selected.isEmpty) return;
  final repo = ref.read(favoritesRepositoryProvider);
  final allAreFav = selected.every((e) => favoriteIds.contains(e.id));
  for (final asset in selected) {
    final isFav = favoriteIds.contains(asset.id);
    if (allAreFav && isFav) {
      await repo.removeFavorite(asset.id);
    } else if (!allAreFav && !isFav) {
      await repo.toggleFavorite(asset.id);
    }
  }
}

Future<void> moveAssetsBatch({
  required BuildContext context,
  required WidgetRef ref,
  required List<AssetEntity> selected,
  required VoidCallback onCompleted,
}) async {
  if (selected.isEmpty) return;
  final albums = ref.read(albumsProvider).value ?? const [];
  final albumNames = albums.map((a) => a.path.name).toList();

  final targetAlbum = await showMoveToAlbumSheet(context, albumNames);
  if (targetAlbum == null || targetAlbum.trim().isEmpty || !context.mounted) {
    return;
  }

  _showBusyOverlay(context, 'Moviendo a $targetAlbum...');
  try {
    await ref
        .read(trashRepositoryProvider)
        .moveManyToAlbum(selected, targetAlbum);
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
    ref.read(galleryControllerProvider.notifier).refresh();
    ref.read(albumsProvider.notifier).refresh();
    ref.invalidate(favoriteAssetsProvider);
    onCompleted();
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      await showMemoriesDialog<void>(
        context: context,
        title: 'No se pudo mover',
        message: friendlyErrorMessage(
          e,
          fallback: 'No se pudieron mover los elementos seleccionados.',
        ),
        actions: [
          MemoriesDialogAction(
            label: 'Aceptar',
            isPrimary: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }
  }
}

bool _isDeletingBatch = false;

Future<void> deleteAssetsBatch({
  required BuildContext context,
  required WidgetRef ref,
  required List<AssetEntity> selected,
  required VoidCallback onCompleted,
}) async {
  if (selected.isEmpty || _isDeletingBatch) return;
  final count = selected.length;

  Future<void> runDelete() async {
    if (_isDeletingBatch || !context.mounted) return;
    _isDeletingBatch = true;
    _showBusyOverlay(context, 'Moviendo a la papelera...');
    try {
      final moved =
          await ref.read(trashRepositoryProvider).moveManyToTrash(selected);
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (moved > 0) {
        ref.read(galleryControllerProvider.notifier).refresh();
        ref.read(albumsProvider.notifier).refresh();
        ref.invalidate(favoriteAssetsProvider);
        onCompleted();
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        await showMemoriesDialog<void>(
          context: context,
          title: 'No se pudo eliminar',
          message: friendlyErrorMessage(
            e,
            fallback: 'No se pudieron mover a la papelera.',
          ),
          actions: [
            MemoriesDialogAction(
              label: 'Aceptar',
              isPrimary: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        );
      }
    } finally {
      _isDeletingBatch = false;
    }
  }

  final systemPrompt =
      await ref.read(trashRepositoryProvider).requiresSystemDeletePrompt();
  if (!context.mounted) return;
  if (systemPrompt) {
    await runDelete();
    return;
  }

  final label = count == 1
      ? '¿Mover este elemento a la papelera? Podrás restaurarlo durante 30 días.'
      : '¿Mover estos $count elementos a la papelera? Podrás restaurarlos durante 30 días.';

  await showMemoriesDialog<void>(
    context: context,
    title: 'Mover a la papelera',
    message: label,
    actions: [
      MemoriesDialogAction(
        label: 'Cancelar',
        onPressed: () => Navigator.of(context).pop(),
      ),
      MemoriesDialogAction(
        label: 'Mover a la papelera',
        isPrimary: true,
        onPressed: () async {
          Navigator.of(context).pop();
          await runDelete();
        },
      ),
    ],
  );
}

void _showBusyOverlay(BuildContext context, String text) {
  showCupertinoDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CupertinoAlertDialog(
      content: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CupertinoActivityIndicator(),
            const SizedBox(height: 12),
            Text(text, style: const TextStyle(fontSize: 13.5)),
          ],
        ),
      ),
    ),
  );
}
