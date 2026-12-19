import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/utils/date_formatters.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/utils/media_share_service.dart';
import 'package:memories/core/widgets/asset_thumbnail_provider.dart';
import 'package:memories/core/widgets/memories_dialog.dart';
import 'package:memories/features/editor/presentation/photo_editor_page.dart';
import 'package:memories/features/favorites/data/favorites_repository.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/trash/data/trash_repository.dart';
import 'package:memories/features/viewer/presentation/exif_info_sheet.dart';
import 'package:memories/features/viewer/presentation/video_player_view.dart';
import 'package:photo_manager/photo_manager.dart';

Future<void> openMediaViewer(
  BuildContext context, {
  required List<AssetEntity> assets,
  required int initialIndex,
  VoidCallback? onMediaMutated,
}) {
  return Navigator.of(context).push(
    CupertinoPageRoute<void>(
      builder: (_) => MediaViewerPage(
        assets: assets,
        initialIndex: initialIndex,
        onMediaMutated: onMediaMutated,
      ),
    ),
  );
}

class MediaViewerPage extends ConsumerStatefulWidget {
  const MediaViewerPage({
    super.key,
    required this.assets,
    required this.initialIndex,
    this.onMediaMutated,
  });

  final List<AssetEntity> assets;
  final int initialIndex;
  final VoidCallback? onMediaMutated;

  @override
  ConsumerState<MediaViewerPage> createState() => _MediaViewerPageState();
}

class _MediaViewerPageState extends ConsumerState<MediaViewerPage> {
  late final PageController _pageController;
  late List<AssetEntity> _assets;
  late int _currentIndex;
  bool _chromeVisible = true;
  bool _isZoomed = false;
  bool _isDeleting = false;
  bool _isSharing = false;
  double _dragOffsetY = 0;

  @override
  void initState() {
    super.initState();
    _assets = List<AssetEntity>.from(widget.assets);
    _currentIndex = widget.initialIndex.clamp(0, _assets.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  AssetEntity get _currentAsset => _assets[_currentIndex];

  void _toggleChrome() {
    setState(() => _chromeVisible = !_chromeVisible);
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_isZoomed) return;
    setState(() {
      _dragOffsetY = (_dragOffsetY + details.delta.dy).clamp(-220.0, 260.0);
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_isZoomed) return;
    final velocity = details.primaryVelocity ?? 0;
    if (_dragOffsetY.abs() > 110 || velocity.abs() > 700) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _dragOffsetY = 0);
  }

  String _formatDateTimeHeader(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${formatDayHeader(dt)} · $hh:$mm';
  }

  Future<void> _shareAsset(AssetEntity asset) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    try {
      await ref.read(mediaShareServiceProvider).shareAssets([asset]);
    } catch (e) {
      if (!mounted) return;
      await showMemoriesDialog<void>(
        context: context,
        title: 'No se pudo compartir',
        message: friendlyErrorMessage(
          e,
          fallback: 'No se pudo abrir el menú para compartir.',
        ),
        actions: [
          MemoriesDialogAction(
            label: 'Aceptar',
            isPrimary: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  Future<void> _confirmAndDelete(AssetEntity asset) async {
    if (_isDeleting) return;
    final systemPrompt =
        await ref.read(trashRepositoryProvider).requiresSystemDeletePrompt();
    if (!mounted) return;
    if (systemPrompt) {
      await _executeDelete(asset);
      return;
    }
    await showMemoriesDialog<void>(
      context: context,
      title: 'Mover a la papelera',
      message:
          'Podrás restaurar este elemento durante 30 días desde Ajustes → Papelera.',
      actions: [
        MemoriesDialogAction(
          label: 'Cancelar',
          onPressed: () => Navigator.of(context).pop(),
        ),
        MemoriesDialogAction(
          label: 'Mover a la papelera',
          isPrimary: true,
          onPressed: () {
            Navigator.of(context).pop();
            _executeDelete(asset);
          },
        ),
      ],
    );
  }

  Future<void> _executeDelete(AssetEntity asset) async {
    if (_isDeleting) return;
    setState(() => _isDeleting = true);
    try {
      final moved = await ref.read(trashRepositoryProvider).moveToTrash(asset);
      if (!mounted) return;
      setState(() => _isDeleting = false);
      if (!moved) return;
      widget.onMediaMutated?.call();
      setState(() {
        _assets.removeAt(_currentIndex);
        if (_currentIndex >= _assets.length && _assets.isNotEmpty) {
          _currentIndex = _assets.length - 1;
        }
      });
      if (_assets.isEmpty) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      await showMemoriesDialog<void>(
        context: context,
        title: 'No se pudo eliminar',
        message: friendlyErrorMessage(
          e,
          fallback: 'No se pudo mover el archivo a la papelera.',
        ),
        actions: [
          MemoriesDialogAction(
            label: 'Aceptar',
            isPrimary: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_assets.isEmpty) {
      return const Scaffold(backgroundColor: Color(0xFF000000));
    }

    final asset = _currentAsset;
    final favoriteIds = ref.watch(favoriteIdsProvider).value ?? const <String>{};
    final isFavorite = favoriteIds.contains(asset.id);
    final isImage = asset.type == AssetType.image;
    final bgOpacity = (1.0 - (_dragOffsetY.abs() / 320)).clamp(0.35, 1.0);

    return Scaffold(
      backgroundColor: Color.fromRGBO(0, 0, 0, bgOpacity),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Transform.translate(
            offset: Offset(0, _dragOffsetY),
            child: GestureDetector(
              onVerticalDragUpdate: _isZoomed ? null : _onVerticalDragUpdate,
              onVerticalDragEnd: _isZoomed ? null : _onVerticalDragEnd,
              child: PageView.builder(
                controller: _pageController,
                physics: _isZoomed
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(),
                itemCount: _assets.length,
                onPageChanged: (index) {
                  setState(() {
                    _currentIndex = index;
                    _isZoomed = false;
                    _dragOffsetY = 0;
                  });
                },
                itemBuilder: (context, index) {
                  final item = _assets[index];
                  if (item.type == AssetType.video) {
                    return VideoPlayerView(
                      key: ValueKey('video_${item.id}'),
                      asset: item,
                      showControls: _chromeVisible,
                      onToggleControls: _toggleChrome,
                    );
                  }
                  return _ZoomablePhotoView(
                    key: ValueKey('photo_${item.id}'),
                    asset: item,
                    onTap: _toggleChrome,
                    onZoomChanged: (zoomed) {
                      if (index == _currentIndex && zoomed != _isZoomed) {
                        setState(() => _isZoomed = zoomed);
                      }
                    },
                  );
                },
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: _chromeVisible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 180),
            child: IgnorePointer(
              ignoring: !_chromeVisible,
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          _ViewerPillButton(
                            icon: CupertinoIcons.chevron_back,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x991C1C1E),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: const Color(0xFF2C2C2E),
                                width: 0.5,
                              ),
                            ),
                            child: Text(
                              _formatDateTimeHeader(asset.createDateTime),
                              style: const TextStyle(
                                color: Color(0xFFFFFFFF),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const Spacer(),
                          const SizedBox(width: 40),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Container(
                        height: 60,
                        decoration: BoxDecoration(
                          color: const Color(0xCC1C1C1E),
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(
                            color: const Color(0xFF2C2C2E),
                            width: 0.5,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _ViewerAction(
                                icon: CupertinoIcons.share,
                                label: 'Compartir',
                                enabled: !_isSharing,
                                onTap: () => _shareAsset(asset),
                              ),
                            ),
                            Expanded(
                              child: _ViewerAction(
                                icon: isFavorite
                                    ? CupertinoIcons.heart_fill
                                    : CupertinoIcons.heart,
                                label: 'Favorito',
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  ref
                                      .read(favoritesRepositoryProvider)
                                      .toggleFavorite(asset.id);
                                },
                              ),
                            ),
                            Expanded(
                              child: _ViewerAction(
                                icon: CupertinoIcons.slider_horizontal_3,
                                label: 'Editar',
                                enabled: isImage,
                                onTap: () async {
                                  final navigator = Navigator.of(context);
                                  final saved = await navigator.push<bool>(
                                    CupertinoPageRoute<bool>(
                                      builder: (_) =>
                                          PhotoEditorPage(asset: asset),
                                    ),
                                  );
                                  if (saved == true && mounted) {
                                    widget.onMediaMutated?.call();
                                    navigator.pop();
                                  }
                                },
                              ),
                            ),
                            Expanded(
                              child: _ViewerAction(
                                icon: CupertinoIcons.info_circle,
                                label: 'Info',
                                onTap: () => showExifInfoSheet(context, asset),
                              ),
                            ),
                            Expanded(
                              child: _ViewerAction(
                                icon: CupertinoIcons.trash,
                                label: 'Eliminar',
                                enabled: !_isDeleting,
                                onTap: () => _confirmAndDelete(asset),
                              ),
                            ),
                          ],
                        ),
                      ),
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

class _ZoomablePhotoView extends StatefulWidget {
  const _ZoomablePhotoView({
    super.key,
    required this.asset,
    required this.onTap,
    required this.onZoomChanged,
  });

  final AssetEntity asset;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePhotoView> createState() => _ZoomablePhotoViewState();
}

class _ZoomablePhotoViewState extends State<_ZoomablePhotoView>
    with SingleTickerProviderStateMixin {
  late final TransformationController _transformController;
  late final AnimationController _animController;
  Animation<Matrix4>? _matrixAnimation;
  File? _fullFile;
  Offset _doubleTapPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    _transformController = TransformationController()
      ..addListener(_handleMatrixChanged);
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        final anim = _matrixAnimation;
        if (anim != null) {
          _transformController.value = anim.value;
        }
      });
    _loadFullFile();
  }

  Future<void> _loadFullFile() async {
    try {
      final file = await widget.asset.file;
      if (!mounted || file == null) return;
      if (await file.exists()) {
        setState(() => _fullFile = file);
      }
    } catch (_) {
      // Fallback to high-res AssetThumbnailProvider already rendered.
    }
  }

  void _handleMatrixChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    widget.onZoomChanged(scale > 1.02);
  }

  void _handleDoubleTap() {
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    final Matrix4 target;
    if (currentScale > 1.2) {
      target = Matrix4.identity();
    } else {
      const zoom = 2.5;
      final dx = -_doubleTapPosition.dx * (zoom - 1);
      final dy = -_doubleTapPosition.dy * (zoom - 1);
      target = Matrix4.identity()
        ..translateByDouble(dx, dy, 0, 1)
        ..scaleByDouble(zoom, zoom, 1, 1);
    }

    _matrixAnimation = Matrix4Tween(
      begin: _transformController.value,
      end: target,
    ).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _animController.forward(from: 0);
  }

  @override
  void dispose() {
    _animController.dispose();
    _transformController.removeListener(_handleMatrixChanged);
    _transformController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fullFile = _fullFile;
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: (details) => _doubleTapPosition = details.localPosition,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _transformController,
        minScale: 1.0,
        maxScale: 5.0,
        child: Center(
          child: Hero(
            tag: 'asset_${widget.asset.id}',
            child: fullFile != null
                ? Image.file(
                    fullFile,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => _HighResThumbnail(
                      asset: widget.asset,
                    ),
                  )
                : _HighResThumbnail(asset: widget.asset),
          ),
        ),
      ),
    );
  }
}

class _HighResThumbnail extends StatelessWidget {
  const _HighResThumbnail({required this.asset});

  final AssetEntity asset;

  @override
  Widget build(BuildContext context) {
    return Image(
      image: AssetThumbnailProvider(
        entity: asset,
        sizePx: 1440,
        quality: 90,
      ),
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const Icon(
        CupertinoIcons.photo,
        size: 48,
        color: Color(0xFF8E8E93),
      ),
    );
  }
}

class _ViewerPillButton extends StatelessWidget {
  const _ViewerPillButton({required this.icon, required this.onPressed});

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

class _ViewerAction extends StatelessWidget {
  const _ViewerAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color =
        enabled ? const Color(0xFFFFFFFF) : const Color(0xFF555558);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
