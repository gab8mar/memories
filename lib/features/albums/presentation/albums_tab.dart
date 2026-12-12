import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/widgets/asset_thumbnail_provider.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/large_title_header.dart';
import 'package:memories/core/widgets/media_grid_tile.dart';
import 'package:memories/features/albums/domain/album_summary.dart';
import 'package:memories/features/albums/presentation/album_detail_page.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';

class AlbumsTab extends ConsumerWidget {
  const AlbumsTab({
    super.key,
    required this.onOpenSettings,
    required this.onOpenSearch,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final albumsAsync = ref.watch(albumsProvider);
    final thumbPx = computeCellThumbPx(context, columns: 2, minPx: 260, maxPx: 540);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        LargeTitleHeader(
          title: 'Álbumes',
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
        CupertinoSliverRefreshControl(
          onRefresh: () => ref.read(albumsProvider.notifier).refresh(),
        ),
        ...albumsAsync.when(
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
                  icon: CupertinoIcons.rectangle_stack,
                  title: 'No se pudieron cargar los álbumes',
                  subtitle: friendlyErrorMessage(error),
                  actionLabel: 'Reintentar',
                  onAction: () => ref.read(albumsProvider.notifier).refresh(),
                ),
              ),
            ),
          ],
          data: (albums) {
            if (albums.isEmpty) {
              return [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: 92),
                    child: EmptyState(
                      icon: CupertinoIcons.rectangle_stack,
                      title: 'Sin álbumes disponibles',
                      subtitle:
                          'Aquí verás las carpetas de fotos y videos de tu dispositivo.',
                    ),
                  ),
                ),
              ];
            }
            return [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 18,
                    childAspectRatio: 0.80,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _AlbumCard(
                      summary: albums[index],
                      thumbPx: thumbPx,
                      palette: p,
                      onTap: () {
                        Navigator.of(context).push(
                          CupertinoPageRoute<void>(
                            builder: (_) =>
                                AlbumDetailPage(album: albums[index].path),
                          ),
                        );
                      },
                    ),
                    childCount: albums.length,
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

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({
    required this.summary,
    required this.thumbPx,
    required this.palette,
    required this.onTap,
  });

  final AlbumSummary summary;
  final int thumbPx;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cover = summary.cover;
    final countLabel = summary.assetCount == 1
        ? '1 elemento'
        : '${summary.assetCount} elementos';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: palette.graphite,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.hairline, width: 0.5),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13.5),
                  child: cover == null
                      ? Icon(
                          CupertinoIcons.rectangle_stack,
                          size: 32,
                          color: palette.textSecondary,
                        )
                      : Image(
                          image: AssetThumbnailProvider(
                            entity: cover,
                            sizePx: thumbPx,
                          ),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.low,
                          errorBuilder: (_, _, _) => Icon(
                            CupertinoIcons.rectangle_stack,
                            size: 32,
                            color: palette.textSecondary,
                          ),
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            summary.path.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            countLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}
