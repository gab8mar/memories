import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/database/app_database.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/widgets/app_background.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/memories_dialog.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/trash/data/trash_repository.dart';
import 'package:memories/features/trash/presentation/trash_controller.dart';

class TrashPage extends ConsumerWidget {
  const TrashPage({super.key});

  Future<void> _confirmEmpty(BuildContext context, WidgetRef ref) async {
    await showMemoriesDialog<void>(
      context: context,
      title: 'Vaciar papelera',
      message:
          'Todos los elementos de la papelera se eliminarán de forma definitiva.',
      actions: [
        MemoriesDialogAction(
          label: 'Cancelar',
          onPressed: () => Navigator.of(context).pop(),
        ),
          MemoriesDialogAction(
            label: 'Vaciar',
            isPrimary: true,
            onPressed: () async {
              Navigator.of(context).pop();
              try {
                await ref.read(trashRepositoryProvider).emptyTrash();
              } catch (e) {
                if (!context.mounted) return;
                await showMemoriesDialog<void>(
                  context: context,
                  title: 'No se pudo vaciar',
                  message: friendlyErrorMessage(
                    e,
                    fallback: 'No se pudo vaciar la papelera.',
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
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final itemsAsync = ref.watch(trashItemsProvider);

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.of(context).pop(),
            child: Icon(
              CupertinoIcons.chevron_back,
              color: p.textPrimary,
              size: 24,
            ),
          ),
          title: const Text('Papelera'),
          actions: [
            if ((itemsAsync.value ?? const []).isNotEmpty)
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                onPressed: () => _confirmEmpty(context, ref),
                child: Text(
                  'Vaciar',
                  style: TextStyle(color: p.textPrimary, fontSize: 15),
                ),
              ),
          ],
        ),
        body: itemsAsync.when(
          loading: () => const Center(child: CupertinoActivityIndicator()),
          error: (err, _) => EmptyState(
            icon: CupertinoIcons.trash,
            title: 'Error al cargar la papelera',
            subtitle: friendlyErrorMessage(
              err,
              fallback: 'No se pudo abrir la papelera.',
            ),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const EmptyState(
                icon: CupertinoIcons.trash,
                title: 'Papelera vacía',
                subtitle:
                    'Las fotos y videos eliminados se conservan 30 días antes de borrarse definitivamente.',
              );
            }
            return ListView.separated(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                return _TrashItemTile(item: items[index], palette: p);
              },
            );
          },
        ),
      ),
    );
  }
}

class _TrashItemTile extends ConsumerWidget {
  const _TrashItemTile({required this.item, required this.palette});

  final TrashItem item;
  final AppPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = TrashRepository.remainingDays(item.deletedAt);
    final name = File(item.originalPath).uri.pathSegments.isNotEmpty
        ? File(item.originalPath).uri.pathSegments.last
        : item.assetId;
    final isVideo = TrashRepository.isVideoPath(item.originalPath);
    final filePath = item.trashedPath;
    final daysText = days == 1 ? '1 día restante' : '$days días restantes';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: palette.graphite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.hairline, width: 0.5),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 56,
              height: 56,
              color: palette.surface,
              child: isVideo || filePath == null
                  ? Icon(
                      isVideo
                          ? CupertinoIcons.play_circle
                          : CupertinoIcons.photo,
                      color: palette.textSecondary,
                    )
                  : Image.file(
                      File(filePath),
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                      errorBuilder: (_, _, _) => Icon(
                        CupertinoIcons.photo,
                        color: palette.textSecondary,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  daysText,
                  style: TextStyle(
                    color: palette.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            onPressed: () async {
              try {
                final restored =
                    await ref.read(trashRepositoryProvider).restoreItem(item);
                if (restored) {
                  ref.read(galleryControllerProvider.notifier).refresh();
                  ref.read(albumsProvider.notifier).refresh();
                }
              } catch (e) {
                if (!context.mounted) return;
                await showMemoriesDialog<void>(
                  context: context,
                  title: 'No se pudo restaurar',
                  message: friendlyErrorMessage(
                    e,
                    fallback: 'No se pudo restaurar este elemento.',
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
            },
            child: Text(
              'Restaurar',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.all(6),
            onPressed: () async {
              try {
                await ref.read(trashRepositoryProvider).deletePermanently(item);
              } catch (e) {
                if (!context.mounted) return;
                await showMemoriesDialog<void>(
                  context: context,
                  title: 'No se pudo eliminar',
                  message: friendlyErrorMessage(
                    e,
                    fallback: 'No se pudo eliminar el archivo.',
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
            },
            child: Icon(
              CupertinoIcons.trash,
              size: 18,
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
