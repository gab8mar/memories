import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/large_title_header.dart';
import 'package:memories/core/widgets/media_grid_tile.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/viewer/presentation/media_viewer_page.dart';
import 'package:memories/features/favorites/data/favorites_repository.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/settings/presentation/grid_columns_controller.dart';

class FavoritesTab extends ConsumerWidget {
  const FavoritesTab({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final assetsAsync = ref.watch(favoriteAssetsProvider);
    final columns = ref.watch(gridColumnsProvider);
    final thumbPx = computeCellThumbPx(context, columns: columns);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        LargeTitleHeader(
          title: 'Favoritos',
          trailing: IconButton(
            tooltip: 'Ajustes',
            onPressed: onOpenSettings,
            icon: Icon(
              CupertinoIcons.gear,
              color: p.textSecondary,
              size: 22,
            ),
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
          data: (assets) {
            if (assets.isEmpty) {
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
                      final asset = assets[index];
                      return MediaGridTile(
                        key: ValueKey(asset.id),
                        asset: asset,
                        thumbPx: thumbPx,
                        isFavorite: true,
                        onTap: () => openMediaViewer(
                          context,
                          assets: assets,
                          initialIndex: index,
                          onMediaMutated: () {
                            ref.invalidate(favoriteAssetsProvider);
                            ref
                                .read(galleryControllerProvider.notifier)
                                .refresh();
                            ref.read(albumsProvider.notifier).refresh();
                          },
                        ),
                        onLongPress: () {
                          HapticFeedback.lightImpact();
                          ref
                              .read(favoritesRepositoryProvider)
                              .toggleFavorite(asset.id);
                        },
                      );
                    },
                    childCount: assets.length,
                  ),
                ),
              ),
            ];
          },
        ),
      ],
    );
  }
}
