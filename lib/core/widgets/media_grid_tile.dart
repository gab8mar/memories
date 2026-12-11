import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/utils/date_formatters.dart';
import 'package:memories/core/widgets/asset_thumbnail_provider.dart';
import 'package:photo_manager/photo_manager.dart';

int computeCellThumbPx(
  BuildContext context, {
  int columns = 3,
  int minPx = 180,
  int maxPx = 420,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final dpr = MediaQuery.devicePixelRatioOf(context);
  final raw = ((width / columns) * dpr).round();
  return raw.clamp(minPx, maxPx);
}

class MediaGridTile extends StatelessWidget {
  const MediaGridTile({
    super.key,
    required this.asset,
    required this.thumbPx,
    required this.isFavorite,
    required this.onTap,
    this.onLongPress,
  });

  final AssetEntity asset;
  final int thumbPx;
  final bool isFavorite;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final isVideo = asset.type == AssetType.video;

    return RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Hero(
          tag: 'asset_${asset.id}',
          child: ColoredBox(
            color: p.graphite,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image(
                  image: AssetThumbnailProvider(
                    entity: asset,
                    sizePx: thumbPx,
                  ),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                  frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                    if (wasSynchronouslyLoaded) return child;
                    return AnimatedOpacity(
                      opacity: frame == null ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 140),
                      curve: Curves.easeOut,
                      child: child,
                    );
                  },
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: p.graphite,
                    child: Icon(
                      CupertinoIcons.photo,
                      size: 20,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                if (isFavorite)
                  const Positioned(
                    left: 6,
                    bottom: 6,
                    child: Icon(
                      CupertinoIcons.heart_fill,
                      size: 13,
                      color: Color(0xFFFFFFFF),
                      shadows: [
                        Shadow(
                          color: Color(0xAA000000),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                  ),
                if (isVideo)
                  Positioned(
                    right: 5,
                    bottom: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xA6000000),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        formatVideoDuration(
                          Duration(seconds: asset.duration),
                        ),
                        style: const TextStyle(
                          color: Color(0xFFFFFFFF),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
