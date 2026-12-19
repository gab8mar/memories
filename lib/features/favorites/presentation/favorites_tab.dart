import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/widgets/batch_media_actions.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/large_title_header.dart';
import 'package:memories/core/widgets/media_grid_tile.dart';
import 'package:memories/core/widgets/selection_action_bar.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/gallery/presentation/selection_controller.dart';
import 'package:memories/features/settings/presentation/grid_columns_controller.dart';
import 'package:memories/features/viewer/presentation/media_viewer_page.dart';

class FavoritesTab extends ConsumerWidget {
  const FavoritesTab({
    super.key,
    required this.onOpenSettings,
    required this.onOpenSearch,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final assetsAsync = ref.watch(favoriteAssetsProvider);
    final favoriteIds = ref.watch(favoriteIdsProvider).value ?? const <String>{};
    final columns = ref.watch(gridColumnsProvider);
    final selection = ref.watch(gallerySelectionProvider);
    final thumbPx = computeCellThumbPx(context, columns: columns);
    final assets = assetsAsync.value ?? const [];
    final selectedAssets =
        assets.where((a) => selection.selectedIds.contains(a.id)).toList();

    return Stack(
      children: [
        CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            if (selection.active)
              SelectionHeaderSliver(
                selectedCount: selection.selectedIds.length,
                allSelected:
                    assets.isNotEmpty &&
                    selection.selectedIds.length == assets.length,
                onCancel: () =>
                    ref.read(gallerySelectionProvider.notifier).exit(),
                onToggleAll: () {
                  final notifier = ref.read(gallerySelectionProvider.notifier);
                  if (selection.selectedIds.length == assets.length) {
                    notifier.clearSelectionOnly();
                  } else {
                    notifier.selectAll(assets.map((e) => e.id));
                  }
                },
              )
            else
              LargeTitleHeader(
                title: 'Favoritos',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Buscar',
                      onPressed: onOpenSearch,
                      icon: Icon(
                        CupertinoIcons.search,
                        color: p.textSecondary,
                        size: 22,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Ajustes',
                      onPressed: onOpenSettings,
                      icon: Icon(
                        CupertinoIcons.gear,
                        color: p.textSecondary,
                        size: 22,
                      ),
                    ),
                  ],
                ),
              ),
            ...assetsAsync.when(
              loading: () => [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 92),
                    child: Center(child: CupertinoActivityIndicator()),
                  ),
                ),
              ],
              error: (error, _) => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 92),
                    child: EmptyState(
                      icon: CupertinoIcons.heart,
                      title: 'No se pudieron cargar tus favoritos',
                      subtitle: friendlyErrorMessage(error),
                      actionLabel: 'Reintentar',
                      onAction: () => ref.invalidate(favoriteAssetsProvider),
                    ),
                  ),
                ),
              ],
              data: (loaded) {
                if (loaded.isEmpty) {
                  return [
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 92),
                        child: EmptyState(
                          icon: CupertinoIcons.heart,
                          title: 'Aún no tienes favoritos',
                          subtitle:
                              'Mantén pulsada una foto o toca el corazón para guardarla aquí.',
                        ),
                      ),
                    ),
                  ];
                }
                return [
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 108),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 2,
                        mainAxisSpacing: 2,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final asset = loaded[index];
                          return MediaGridTile(
                            key: ValueKey(asset.id),
                            asset: asset,
                            thumbPx: thumbPx,
                            isFavorite: true,
                            selectionMode: selection.active,
                            isSelected: selection.selectedIds.contains(asset.id),
                            onTap: () {
                              if (selection.active) {
                                HapticFeedback.selectionClick();
                                ref
                                    .read(gallerySelectionProvider.notifier)
                                    .toggle(asset.id);
                                return;
                              }
                              openMediaViewer(
                                context,
                                assets: loaded,
                                initialIndex: index,
                                onMediaMutated: () {
                                  ref.invalidate(favoriteAssetsProvider);
                                  ref
                                      .read(galleryControllerProvider.notifier)
                                      .refresh();
                                  ref.read(albumsProvider.notifier).refresh();
                                },
                              );
                            },
                            onLongPress: () {
                              HapticFeedback.mediumImpact();
                              if (selection.active) {
                                ref
                                    .read(gallerySelectionProvider.notifier)
                                    .toggle(asset.id);
                              } else {
                                ref
                                    .read(gallerySelectionProvider.notifier)
                                    .start(asset.id);
                              }
                            },
                          );
                        },
                        childCount: loaded.length,
                      ),
                    ),
                  ),
                ];
              },
            ),
          ],
        ),
        if (selection.active)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SelectionBottomBar(
              enabled: selectedAssets.isNotEmpty,
              onShare: () => shareAssetsBatch(
                context: context,
                ref: ref,
                selected: selectedAssets,
                onCompleted: () =>
                    ref.read(gallerySelectionProvider.notifier).exit(),
              ),
              onFavorite: () async {
                await toggleFavoritesBatch(
                  ref: ref,
                  selected: selectedAssets,
                  favoriteIds: favoriteIds,
                );
                ref.read(gallerySelectionProvider.notifier).exit();
              },
              onMove: () => moveAssetsBatch(
                context: context,
                ref: ref,
                selected: selectedAssets,
                onCompleted: () =>
                    ref.read(gallerySelectionProvider.notifier).exit(),
              ),
              onDelete: () => deleteAssetsBatch(
                context: context,
                ref: ref,
                selected: selectedAssets,
                onCompleted: () =>
                    ref.read(gallerySelectionProvider.notifier).exit(),
              ),
            ),
          ),
      ],
    );
  }
}
