import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/database/app_database.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/utils/date_formatters.dart';
import 'package:memories/core/widgets/app_background.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/media_grid_tile.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/gallery/data/gallery_repository.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/search/data/search_repository.dart';
import 'package:memories/features/search/domain/search_matcher.dart';
import 'package:memories/features/settings/presentation/grid_columns_controller.dart';
import 'package:memories/features/viewer/presentation/media_viewer_page.dart';
import 'package:photo_manager/photo_manager.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  static const List<String> _quickChips = [
    'Cédula',
    'Documentos',
    'Facturas',
    'Capturas',
    'Personas',
    'Mascotas',
    'Comida',
    'Videos',
  ];

  final TextEditingController _queryController = TextEditingController();
  final Map<String, MediaSearchIndexData> _indexMap = {};
  List<AssetEntity> _allAssets = const [];
  bool _loadingAssets = true;
  bool _indexing = false;
  int _indexedCount = 0;
  int _totalToIndex = 0;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _initSearch();
  }

  @override
  void dispose() {
    _disposed = true;
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _initSearch() async {
    try {
      final repo = ref.read(searchRepositoryProvider);
      final cached = await repo.loadAllIndexEntries();
      if (_disposed) return;
      _indexMap.addAll(cached);

      final galleryRepo = ref.read(galleryRepositoryProvider);
      final album = await galleryRepo.getAllMediaAlbum();
      if (_disposed) return;
      if (album == null) {
        setState(() => _loadingAssets = false);
        return;
      }

      final count = await album.assetCountAsync;
      final capped = count > 2000 ? 2000 : count;
      final assets = capped == 0
          ? <AssetEntity>[]
          : await galleryRepo.fetchRange(album, start: 0, end: capped);
      if (_disposed) return;

      setState(() {
        _allAssets = assets;
        _loadingAssets = false;
      });

      unawaited(_indexMissingInBackground(assets));
    } catch (_) {
      if (_disposed) return;
      setState(() => _loadingAssets = false);
    }
  }

  Future<void> _indexMissingInBackground(List<AssetEntity> assets) async {
    final repo = ref.read(searchRepositoryProvider);
    final pending = assets.where((asset) {
      final existing = _indexMap[asset.id];
      final mod = asset.modifiedDateTime.millisecondsSinceEpoch;
      return existing == null || existing.modifiedAt != mod;
    }).toList();

    if (pending.isEmpty || _disposed) return;
    setState(() {
      _indexing = true;
      _indexedCount = 0;
      _totalToIndex = pending.length;
    });

    for (var i = 0; i < pending.length; i++) {
      if (_disposed) return;
      final asset = pending[i];
      final entry = await repo.indexAsset(asset);
      if (_disposed) return;
      if (entry != null) {
        _indexMap[asset.id] = entry;
      }
      if (i % 4 == 0 || i == pending.length - 1) {
        setState(() => _indexedCount = i + 1);
      }
    }

    if (!_disposed) {
      setState(() => _indexing = false);
    }
  }

  List<AssetEntity> _filterResults() {
    final query = _queryController.text.trim();
    if (query.isEmpty) return const [];

    return _allAssets.where((asset) {
      final entry = _indexMap[asset.id];
      final dateText = formatDayHeader(asset.createDateTime);
      return matchesSearchQuery(
        query: query,
        ocrText: entry?.ocrText ?? '',
        labels: entry?.labels ?? '',
        fileName: asset.title ?? entry?.fileName ?? '',
        albumName: asset.relativePath ?? entry?.albumName ?? '',
        isVideo: asset.type == AssetType.video,
        dateText: dateText,
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final columns = ref.watch(gridColumnsProvider);
    final thumbPx = computeCellThumbPx(context, columns: columns);
    final favoriteIds = ref.watch(favoriteIdsProvider).value ?? const <String>{};
    final query = _queryController.text.trim();
    final results = _filterResults();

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
          titleSpacing: 0,
          title: Padding(
            padding: const EdgeInsets.only(right: 16),
            child: CupertinoSearchTextField(
              controller: _queryController,
              autofocus: true,
              placeholder: 'Buscar cédula, factura, persona, fecha...',
              style: TextStyle(color: p.textPrimary, fontSize: 15),
              placeholderStyle: TextStyle(
                color: p.textSecondary,
                fontSize: 14,
              ),
              backgroundColor: p.graphite,
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        body: Column(
          children: [
            if (_indexing && _totalToIndex > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Analizando fotos sin conexión...',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '$_indexedCount / $_totalToIndex',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(1),
                      child: LinearProgressIndicator(
                        value: _indexedCount / _totalToIndex,
                        minHeight: 2,
                        backgroundColor: p.hairline,
                        valueColor: AlwaysStoppedAnimation<Color>(p.accent),
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                itemCount: _quickChips.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final label = _quickChips[index];
                  final selected =
                      normalizeSearchText(query) == normalizeSearchText(label);
                  return GestureDetector(
                    onTap: () {
                      _queryController.text = label;
                      _queryController.selection = TextSelection.collapsed(
                        offset: label.length,
                      );
                      setState(() {});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? p.accent : p.graphite,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: p.hairline, width: 0.5),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          color: selected ? p.bg : p.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: _loadingAssets
                  ? const Center(child: CupertinoActivityIndicator())
                  : query.isEmpty
                  ? const EmptyState(
                      icon: CupertinoIcons.search,
                      title: 'Búsqueda inteligente sin conexión',
                      subtitle:
                          'Busca texto dentro de fotos (ej. cédula, factura), objetos, personas, carpetas o fechas.',
                    )
                  : results.isEmpty
                  ? EmptyState(
                      icon: CupertinoIcons.search,
                      title: 'Sin resultados',
                      subtitle: _indexing
                          ? 'Seguimos analizando tus fotos; los resultados aparecerán automáticamente.'
                          : 'Prueba con otra palabra como documento, factura, persona o carpeta.',
                    )
                  : GridView.builder(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: const EdgeInsets.only(bottom: 24),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 2,
                        mainAxisSpacing: 2,
                      ),
                      itemCount: results.length,
                      itemBuilder: (context, index) {
                        final asset = results[index];
                        return MediaGridTile(
                          key: ValueKey('search_${asset.id}'),
                          asset: asset,
                          thumbPx: thumbPx,
                          isFavorite: favoriteIds.contains(asset.id),
                          onTap: () {
                            openMediaViewer(
                              context,
                              assets: results,
                              initialIndex: index,
                              onMediaMutated: () {
                                _initSearch();
                                ref
                                    .read(galleryControllerProvider.notifier)
                                    .refresh();
                                ref.read(albumsProvider.notifier).refresh();
                              },
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
