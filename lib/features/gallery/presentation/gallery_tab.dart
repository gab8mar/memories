import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/grouped_media_slivers.dart';
import 'package:memories/core/widgets/large_title_header.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/favorites/data/favorites_repository.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/gallery/domain/date_section.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/settings/presentation/grid_columns_controller.dart';
import 'package:memories/features/viewer/presentation/media_viewer_page.dart';
import 'package:photo_manager/photo_manager.dart';

class GalleryTab extends ConsumerStatefulWidget {
  const GalleryTab({
    super.key,
    required this.onOpenSettings,
    this.enableMediaChangeNotify = true,
  });

  final VoidCallback onOpenSettings;
  final bool enableMediaChangeNotify;

  @override
  ConsumerState<GalleryTab> createState() => _GalleryTabState();
}

class _GalleryTabState extends ConsumerState<GalleryTab>
    with WidgetsBindingObserver {
  Timer? _changeDebounce;

  void _onMediaChanged(MethodCall _) {
    if (!mounted) return;
    _changeDebounce?.cancel();
    _changeDebounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      ref.read(galleryControllerProvider.notifier).refresh();
      ref.read(albumsProvider.notifier).refresh();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.enableMediaChangeNotify) {
      PhotoManager.addChangeCallback(_onMediaChanged);
      PhotoManager.startChangeNotify();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final galleryState = ref.read(galleryControllerProvider);
      if (galleryState.error != null) {
        ref.read(galleryControllerProvider.notifier).refresh();
      }
    }
  }

  @override
  void dispose() {
    _changeDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (widget.enableMediaChangeNotify) {
      PhotoManager.removeChangeCallback(_onMediaChanged);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final state = ref.watch(galleryControllerProvider);
    final favoriteIds = ref.watch(favoriteIdsProvider).value ?? const <String>{};
    final columns = ref.watch(gridColumnsProvider);
    final sections = groupByDay(state.items, (e) => e.createDateTime);

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 900) {
          ref.read(galleryControllerProvider.notifier).loadMore();
        }
        return false;
      },
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          LargeTitleHeader(
            title: 'Fotos',
            trailing: IconButton(
              tooltip: 'Ajustes',
              onPressed: widget.onOpenSettings,
              icon: Icon(
                CupertinoIcons.gear,
                color: p.textSecondary,
                size: 22,
              ),
            ),
          ),
          CupertinoSliverRefreshControl(
            onRefresh: () =>
                ref.read(galleryControllerProvider.notifier).refresh(),
          ),
          if (state.isLoading && state.items.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: 92),
                child: Center(child: CupertinoActivityIndicator()),
              ),
            )
          else if (state.error != null && state.items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 92),
                child: EmptyState(
                  icon: CupertinoIcons.photo_on_rectangle,
                  title: 'No se pudieron cargar las fotos',
                  subtitle: state.error!,
                  actionLabel: 'Reintentar',
                  onAction: () =>
                      ref.read(galleryControllerProvider.notifier).refresh(),
                ),
              ),
            )
          else if (state.items.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: 92),
                child: EmptyState(
                  icon: CupertinoIcons.photo_on_rectangle,
                  title: 'Sin fotos ni videos',
                  subtitle:
                      'Las fotos y videos de tu dispositivo aparecerán aquí.',
                ),
              ),
            )
          else
            ...buildDateGroupedSlivers(
              context: context,
              sections: sections,
              favoriteIds: favoriteIds,
              isLoadingMore: state.isLoadingMore,
              columns: columns,
              onTapAsset: (asset) {
                final flat = sections.expand((s) => s.items).toList();
                final idx = flat.indexWhere((e) => e.id == asset.id);
                openMediaViewer(
                  context,
                  assets: flat,
                  initialIndex: idx < 0 ? 0 : idx,
                  onMediaMutated: () {
                    ref.read(galleryControllerProvider.notifier).refresh();
                    ref.read(albumsProvider.notifier).refresh();
                  },
                );
              },
              onLongPressAsset: (asset) {
                HapticFeedback.lightImpact();
                ref.read(favoritesRepositoryProvider).toggleFavorite(asset.id);
              },
            ),
        ],
      ),
    );
  }
}
