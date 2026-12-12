import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/widgets/media_grid_tile.dart';
import 'package:memories/features/gallery/domain/date_section.dart';
import 'package:photo_manager/photo_manager.dart';

List<Widget> buildDateGroupedSlivers({
  required BuildContext context,
  required List<DateSection<AssetEntity>> sections,
  required Set<String> favoriteIds,
  required bool isLoadingMore,
  required void Function(AssetEntity asset) onTapAsset,
  required void Function(AssetEntity asset) onLongPressAsset,
  bool selectionMode = false,
  Set<String> selectedIds = const {},
  int columns = 3,
  double bottomPadding = 108,
}) {
  final p = AppPalette.of(context);
  final thumbPx = computeCellThumbPx(context, columns: columns);

  return [
    for (final section in sections)
      SliverMainAxisGroup(
        slivers: [
          PinnedHeaderSliver(
            child: Container(
              color: p.bg.withValues(alpha: 0.72),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: [
                  Text(
                    section.title,
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${section.items.length}',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 2,
              mainAxisSpacing: 2,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final asset = section.items[index];
                return MediaGridTile(
                  key: ValueKey(asset.id),
                  asset: asset,
                  thumbPx: thumbPx,
                  isFavorite: favoriteIds.contains(asset.id),
                  selectionMode: selectionMode,
                  isSelected: selectedIds.contains(asset.id),
                  onTap: () => onTapAsset(asset),
                  onLongPress: () => onLongPressAsset(asset),
                );
              },
              childCount: section.items.length,
            ),
          ),
        ],
      ),
    if (isLoadingMore)
      const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(child: CupertinoActivityIndicator()),
        ),
      ),
    SliverToBoxAdapter(child: SizedBox(height: bottomPadding)),
  ];
}
