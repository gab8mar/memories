import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/utils/date_formatters.dart';
import 'package:memories/core/widgets/asset_thumbnail_provider.dart';
import 'package:memories/features/favorites/data/favorites_repository.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:photo_manager/photo_manager.dart';

Future<void> openQuickPreview(BuildContext context, AssetEntity asset) {
  return Navigator.of(context).push(
    CupertinoPageRoute<void>(
      builder: (_) => QuickPreviewPage(asset: asset),
    ),
  );
}

class QuickPreviewPage extends ConsumerWidget {
  const QuickPreviewPage({super.key, required this.asset});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favoriteIds = ref.watch(favoriteIdsProvider).value ?? const <String>{};
    final isFavorite = favoriteIds.contains(asset.id);
    final isVideo = asset.type == AssetType.video;

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Hero(
              tag: 'asset_${asset.id}',
              child: Image(
                image: AssetThumbnailProvider(
                  entity: asset,
                  sizePx: 1080,
                  quality: 90,
                ),
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const Icon(
                  CupertinoIcons.photo,
                  size: 48,
                  color: Color(0xFF8E8E93),
                ),
              ),
            ),
          ),
          if (isVideo)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xB31C1C1E),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: const Color(0xFF2C2C2E),
                    width: 0.5,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      CupertinoIcons.play_fill,
                      size: 36,
                      color: Color(0xFFFFFFFF),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      formatVideoDuration(Duration(seconds: asset.duration)),
                      style: const TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Reproductor de video disponible en Fase 3',
                      style: TextStyle(
                        color: Color(0xFF8E8E93),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    _OverlayIconButton(
                      icon: CupertinoIcons.xmark,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x991C1C1E),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        formatDayHeader(asset.createDateTime),
                        style: const TextStyle(
                          color: Color(0xFFFFFFFF),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const Spacer(),
                    _OverlayIconButton(
                      icon: isFavorite
                          ? CupertinoIcons.heart_fill
                          : CupertinoIcons.heart,
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        ref
                            .read(favoritesRepositoryProvider)
                            .toggleFavorite(asset.id);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  const _OverlayIconButton({
    required this.icon,
    required this.onPressed,
  });

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: const Color(0x991C1C1E),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF2C2C2E), width: 0.5),
        ),
        child: Icon(icon, size: 19, color: const Color(0xFFFFFFFF)),
      ),
    );
  }
}
