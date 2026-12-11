import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/widgets/app_background.dart';
import 'package:memories/core/widgets/asset_thumbnail_provider.dart';
import 'package:memories/core/widgets/empty_state.dart';
import 'package:memories/core/widgets/media_grid_tile.dart';
import 'package:memories/features/gallery/data/gallery_repository.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

class BackgroundPhotoPickerPage extends StatefulWidget {
  const BackgroundPhotoPickerPage({super.key});

  @override
  State<BackgroundPhotoPickerPage> createState() =>
      _BackgroundPhotoPickerPageState();
}

class _BackgroundPhotoPickerPageState extends State<BackgroundPhotoPickerPage> {
  final List<AssetEntity> _images = [];
  AssetPathEntity? _album;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _saving = false;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    try {
      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        onlyAll: true,
        filterOption: GalleryRepository.defaultFilter,
      );
      if (!mounted) return;
      if (paths.isEmpty) {
        setState(() {
          _isLoading = false;
          _hasMore = false;
        });
        return;
      }
      final album = paths.first;
      final fetched = await album.getAssetListPaged(
        page: 0,
        size: GalleryRepository.defaultPageSize,
      );
      if (!mounted) return;
      setState(() {
        _album = album;
        _images
          ..clear()
          ..addAll(fetched);
        _page = 0;
        _hasMore = fetched.length == GalleryRepository.defaultPageSize;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasMore = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final album = _album;
    if (_isLoading || _isLoadingMore || !_hasMore || album == null) return;
    setState(() => _isLoadingMore = true);
    final nextPage = _page + 1;
    try {
      final fetched = await album.getAssetListPaged(
        page: nextPage,
        size: GalleryRepository.defaultPageSize,
      );
      if (!mounted) return;
      final existing = _images.map((e) => e.id).toSet();
      setState(() {
        _images.addAll(fetched.where((e) => !existing.contains(e.id)));
        _page = nextPage;
        _hasMore = fetched.length == GalleryRepository.defaultPageSize;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingMore = false);
    }
  }

  Future<void> _selectAsset(AssetEntity asset) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final file = await asset.file;
      if (file == null || !await file.exists()) {
        if (!mounted) return;
        setState(() => _saving = false);
        return;
      }
      final supportDir = await getApplicationSupportDirectory();
      final brandingDir = Directory('${supportDir.path}/branding');
      if (await brandingDir.exists()) {
        await for (final entity in brandingDir.list()) {
          if (entity is File &&
              entity.uri.pathSegments.last.startsWith('custom_bg_')) {
            await entity.delete();
          }
        }
      } else {
        await brandingDir.create(recursive: true);
      }

      final ts = DateTime.now().millisecondsSinceEpoch;
      final destPath = '${brandingDir.path}/custom_bg_$ts.jpg';
      await file.copy(destPath);
      if (!mounted) return;
      Navigator.of(context).pop(destPath);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final thumbPx = computeCellThumbPx(context, columns: 3);

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Icon(
              CupertinoIcons.chevron_back,
              color: p.textPrimary,
              size: 24,
            ),
          ),
          title: const Text('Elegir foto de fondo'),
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
              child: _isLoading
                  ? const Center(child: CupertinoActivityIndicator())
                  : _images.isEmpty
                  ? const EmptyState(
                      icon: CupertinoIcons.photo,
                      title: 'Sin fotos disponibles',
                      subtitle:
                          'Agrega una foto a tu dispositivo para usarla como fondo.',
                    )
                  : CustomScrollView(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      slivers: [
                        SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 2,
                                mainAxisSpacing: 2,
                              ),
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final asset = _images[index];
                              return GestureDetector(
                                onTap: () => _selectAsset(asset),
                                child: ColoredBox(
                                  color: p.graphite,
                                  child: Image(
                                    image: AssetThumbnailProvider(
                                      entity: asset,
                                      sizePx: thumbPx,
                                    ),
                                    fit: BoxFit.cover,
                                    gaplessPlayback: true,
                                    filterQuality: FilterQuality.low,
                                  ),
                                ),
                              );
                            },
                            childCount: _images.length,
                          ),
                        ),
                        if (_isLoadingMore)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Center(
                                child: CupertinoActivityIndicator(),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            if (_saving)
              const ColoredBox(
                color: Color(0x88000000),
                child: Center(
                  child: CupertinoActivityIndicator(color: Color(0xFFFFFFFF)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
