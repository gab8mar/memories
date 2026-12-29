import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/widgets/batch_media_actions.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/grouped_media_slivers.dart';
import 'package:memories/core/widgets/large_title_header.dart';
import 'package:memories/core/widgets/selection_action_bar.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/cloud_import/presentation/google_photos_import_page.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/gallery/domain/date_section.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/gallery/presentation/selection_controller.dart';
import 'package:memories/features/settings/presentation/grid_columns_controller.dart';
import 'package:memories/features/viewer/presentation/media_viewer_page.dart';
import 'package:photo_manager/photo_manager.dart';

class GalleryTab extends ConsumerStatefulWidget {
  const GalleryTab({
    super.key,
    required this.onOpenSettings,
    required this.onOpenSearch,
    this.enableMediaChangeNotify = true,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSearch;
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
    final selection = ref.watch(gallerySelectionProvider);
    final sections = groupByDay(state.items, (e) => e.createDateTime);
    final flat = sections.expand((s) => s.items).toList();
    final selectedAssets =
        flat.where((a) => selection.selectedIds.contains(a.id)).toList();

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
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
              if (selection.active)
                SelectionHeaderSliver(
                  selectedCount: selection.selectedIds.length,
                  allSelected:
                      flat.isNotEmpty &&
                      selection.selectedIds.length == flat.length,
                  onCancel: () =>
                      ref.read(gallerySelectionProvider.notifier).exit(),
                  onToggleAll: () {
                    final notifier = ref.read(gallerySelectionProvider.notifier);
                    if (selection.selectedIds.length == flat.length) {
                      notifier.clearSelectionOnly();
                    } else {
                      notifier.selectAll(flat.map((e) => e.id));
                    }
                  },
                )
              else
                LargeTitleHeader(
                  title: 'Fotos',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Buscar',
                        onPressed: widget.onOpenSearch,
                        icon: Icon(
                          CupertinoIcons.search,
                          color: p.textSecondary,
                          size: 22,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Ajustes',
                        onPressed: widget.onOpenSettings,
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
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 92),
                    child: EmptyState(
                      icon: CupertinoIcons.photo_on_rectangle,
                      title: 'Sin fotos ni videos',
                      subtitle:
                          'Las fotos y videos de tu dispositivo aparecerán aquí, o puedes importarlas desde Google Fotos.',
                      actionLabel: 'Importar desde Google Fotos',
                      onAction: () {
                        Navigator.of(context).push(
                          CupertinoPageRoute<void>(
                            builder: (_) => const GooglePhotosImportPage(),
                          ),
                        );
                      },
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
                  selectionMode: selection.active,
                  selectedIds: selection.selectedIds,
                  onTapAsset: (asset) {
                    if (selection.active) {
                      HapticFeedback.selectionClick();
                      ref
                          .read(gallerySelectionProvider.notifier)
                          .toggle(asset.id);
                      return;
                    }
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
                ),
            ],
          ),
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
