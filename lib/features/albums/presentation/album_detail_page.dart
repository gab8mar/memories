import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/widgets/app_background.dart';
import 'package:memories/core/widgets/batch_media_actions.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/grouped_media_slivers.dart';
import 'package:memories/core/widgets/selection_action_bar.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/gallery/data/gallery_repository.dart';
import 'package:memories/features/gallery/domain/date_section.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/settings/presentation/grid_columns_controller.dart';
import 'package:memories/features/viewer/presentation/media_viewer_page.dart';
import 'package:photo_manager/photo_manager.dart';

class AlbumDetailPage extends ConsumerStatefulWidget {
  const AlbumDetailPage({super.key, required this.album});

  final AssetPathEntity album;

  @override
  ConsumerState<AlbumDetailPage> createState() => _AlbumDetailPageState();
}

class _AlbumDetailPageState extends ConsumerState<AlbumDetailPage> {
  final List<AssetEntity> _items = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  int _page = 0;
  String? _error;
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final fetched = await ref
          .read(galleryRepositoryProvider)
          .fetchPage(widget.album, page: 0);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(fetched);
        _page = 0;
        _hasMore = fetched.length == GalleryRepository.defaultPageSize;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = friendlyErrorMessage(
          e,
          fallback: 'No se pudo cargar este álbum.',
        );
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isLoading || _isLoadingMore || !_hasMore) return;
    setState(() => _isLoadingMore = true);
    final nextPage = _page + 1;
    try {
      final fetched = await ref
          .read(galleryRepositoryProvider)
          .fetchPage(widget.album, page: nextPage);
      if (!mounted) return;
      final existingIds = _items.map((e) => e.id).toSet();
      final uniqueNew = fetched.where((e) => !existingIds.contains(e.id));
      setState(() {
        _items.addAll(uniqueNew);
        _page = nextPage;
        _hasMore = fetched.length == GalleryRepository.defaultPageSize;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelected(String id) {
    setState(() {
      if (!_selectedIds.add(id)) {
        _selectedIds.remove(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final favoriteIds = ref.watch(favoriteIdsProvider).value ?? const <String>{};
    final columns = ref.watch(gridColumnsProvider);
    final sections = groupByDay(_items, (e) => e.createDateTime);
    final flat = sections.expand((s) => s.items).toList();
    final selectedAssets =
        flat.where((a) => _selectedIds.contains(a.id)).toList();

    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) {
          _exitSelection();
        }
      },
      child: AppBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            leading: _selectionMode
                ? CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: _exitSelection,
                    child: Icon(
                      CupertinoIcons.xmark,
                      color: p.textPrimary,
                      size: 20,
                    ),
                  )
                : CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).pop(),
                    child: Icon(
                      CupertinoIcons.chevron_back,
                      color: p.textPrimary,
                      size: 24,
                    ),
                  ),
            title: Text(
              _selectionMode
                  ? (_selectedIds.length == 1
                        ? '1 seleccionado'
                        : '${_selectedIds.length} seleccionados')
                  : widget.album.name,
            ),
            actions: [
              if (_selectionMode)
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onPressed: () {
                    setState(() {
                      if (_selectedIds.length == flat.length) {
                        _selectedIds.clear();
                      } else {
                        _selectedIds
                          ..clear()
                          ..addAll(flat.map((e) => e.id));
                      }
                    });
                  },
                  child: Text(
                    _selectedIds.length == flat.length ? 'Ninguno' : 'Todo',
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          body: Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.metrics.extentAfter < 900) {
                    _loadMore();
                  }
                  return false;
                },
                child: CustomScrollView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    CupertinoSliverRefreshControl(onRefresh: _loadInitial),
                    if (_isLoading && _items.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: CupertinoActivityIndicator()),
                      )
                    else if (_error != null && _items.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyState(
                          icon: CupertinoIcons.rectangle_stack,
                          title: 'No se pudo cargar el álbum',
                          subtitle: _error!,
                          actionLabel: 'Reintentar',
                          onAction: _loadInitial,
                        ),
                      )
                    else if (_items.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyState(
                          icon: CupertinoIcons.rectangle_stack,
                          title: 'Álbum vacío',
                          subtitle: 'No hay elementos en esta carpeta.',
                        ),
                      )
                    else
                      ...buildDateGroupedSlivers(
                        context: context,
                        sections: sections,
                        favoriteIds: favoriteIds,
                        isLoadingMore: _isLoadingMore,
                        columns: columns,
                        selectionMode: _selectionMode,
                        selectedIds: _selectedIds,
                        bottomPadding: _selectionMode ? 108 : 32,
                        onTapAsset: (asset) {
                          if (_selectionMode) {
                            HapticFeedback.selectionClick();
                            _toggleSelected(asset.id);
                            return;
                          }
                          final idx = flat.indexWhere((e) => e.id == asset.id);
                          openMediaViewer(
                            context,
                            assets: flat,
                            initialIndex: idx < 0 ? 0 : idx,
                            onMediaMutated: () {
                              _loadInitial();
                              ref
                                  .read(galleryControllerProvider.notifier)
                                  .refresh();
                              ref.read(albumsProvider.notifier).refresh();
                            },
                          );
                        },
                        onLongPressAsset: (asset) {
                          HapticFeedback.mediumImpact();
                          if (_selectionMode) {
                            _toggleSelected(asset.id);
                          } else {
                            setState(() {
                              _selectionMode = true;
                              _selectedIds
                                ..clear()
                                ..add(asset.id);
                            });
                          }
                        },
                      ),
                  ],
                ),
              ),
              if (_selectionMode)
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
                      onCompleted: _exitSelection,
                    ),
                    onFavorite: () async {
                      await toggleFavoritesBatch(
                        ref: ref,
                        selected: selectedAssets,
                        favoriteIds: favoriteIds,
                      );
                      _exitSelection();
                    },
                    onMove: () => moveAssetsBatch(
                      context: context,
                      ref: ref,
                      selected: selectedAssets,
                      onCompleted: () {
                        _exitSelection();
                        _loadInitial();
                      },
                    ),
                    onDelete: () => deleteAssetsBatch(
                      context: context,
                      ref: ref,
                      selected: selectedAssets,
                      onCompleted: () {
                        _exitSelection();
                        _loadInitial();
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
