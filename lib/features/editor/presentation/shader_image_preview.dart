import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/features/editor/domain/edit_state.dart';

class ShaderImagePreview extends StatefulWidget {
  const ShaderImagePreview({
    super.key,
    required this.imageFile,
    required this.editState,
    required this.showCropOverlay,
    required this.onCropRectChanged,
    required this.onImageLoaded,
  });

  final File imageFile;
  final PhotoEditState editState;
  final bool showCropOverlay;
  final ValueChanged<Rect> onCropRectChanged;
  final ValueChanged<Size> onImageLoaded;

  @override
  State<ShaderImagePreview> createState() => _ShaderImagePreviewState();
}

class _ShaderImagePreviewState extends State<ShaderImagePreview> {
  ui.FragmentProgram? _program;
  ui.Image? _image;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadResources();
  }

  @override
  void didUpdateWidget(covariant ShaderImagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageFile.path != widget.imageFile.path) {
      _loadResources();
    }
  }

  Future<void> _loadResources() async {
    try {
      final programFuture = ui.FragmentProgram.fromAsset(
        'shaders/adjustments.frag',
      );
      final bytes = await widget.imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1440);
      final frame = await codec.getNextFrame();
      final program = await programFuture;
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      _image?.dispose();
      setState(() {
        _program = program;
        _image = frame.image;
        _error = null;
      });
      widget.onImageLoaded(
        Size(frame.image.width.toDouble(), frame.image.height.toDouble()),
      );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = friendlyErrorMessage(
          e,
          fallback: 'No se pudo cargar la vista previa.',
        ),
      );
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 14),
          ),
        ),
      );
    }

    final image = _image;
    final program = _program;
    if (image == null || program == null) {
      return const Center(
        child: CupertinoActivityIndicator(color: Color(0xFFFFFFFF)),
      );
    }

    final quarters = widget.editState.rotationQuarters % 4;
    final isSwapped = quarters.isOdd;
    final orientedAspect = isSwapped
        ? image.height / image.width
        : image.width / image.height;

    return LayoutBuilder(
      builder: (context, constraints) {
        final fitted = applyBoxFit(
          BoxFit.contain,
          Size(image.width.toDouble(), image.height.toDouble()),
          constraints.biggest,
        );
        final drawSize = fitted.destination;

        return Center(
          child: SizedBox(
            width: drawSize.width,
            height: drawSize.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRect(
                  child: CustomPaint(
                    painter: _ShaderImagePainter(
                      program: program,
                      image: image,
                      editState: widget.editState,
                    ),
                  ),
                ),
                if (widget.showCropOverlay)
                  _CropOverlay(
                    cropRect: widget.editState.cropRect,
                    onChanged: widget.onCropRectChanged,
                  )
                else if (widget.editState.cropRect !=
                    const Rect.fromLTWH(0, 0, 1, 1))
                  _StaticCropMask(cropRect: widget.editState.cropRect),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ShaderImagePainter extends CustomPainter {
  const _ShaderImagePainter({
    required this.program,
    required this.image,
    required this.editState,
  });

  final ui.FragmentProgram program;
  final ui.Image image;
  final PhotoEditState editState;

  @override
  void paint(Canvas canvas, Size size) {
    final quarters = editState.rotationQuarters % 4;
    final isSwapped = quarters.isOdd;
    final baseSize = isSwapped ? Size(size.height, size.width) : size;

    final shader = program.fragmentShader()
      ..setFloat(0, baseSize.width)
      ..setFloat(1, baseSize.height)
      ..setFloat(2, editState.brightness)
      ..setFloat(3, editState.contrast)
      ..setFloat(4, editState.exposure)
      ..setFloat(5, editState.sharpness)
      ..setImageSampler(0, image);

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(
      (quarters * math.pi / 2) + (editState.straightenDegrees * math.pi / 180),
    );
    canvas.translate(-baseSize.width / 2, -baseSize.height / 2);

    canvas.scale(
      baseSize.width / image.width,
      baseSize.height / image.height,
    );

    final paint = Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.medium;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShaderImagePainter oldDelegate) {
    return oldDelegate.image != image || oldDelegate.editState != editState;
  }
}

class _StaticCropMask extends StatelessWidget {
  const _StaticCropMask({required this.cropRect});

  final Rect cropRect;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _CropOverlayPainter(cropRect: cropRect, showGrid: false),
    );
  }
}

class _CropOverlay extends StatefulWidget {
  const _CropOverlay({
    required this.cropRect,
    required this.onChanged,
  });

  final Rect cropRect;
  final ValueChanged<Rect> onChanged;

  @override
  State<_CropOverlay> createState() => _CropOverlayState();
}

enum _DragHandle { none, topLeft, topRight, bottomLeft, bottomRight, move }

class _CropOverlayState extends State<_CropOverlay> {
  _DragHandle _activeHandle = _DragHandle.none;

  _DragHandle _hitTest(Offset local, Size size) {
    final r = Rect.fromLTRB(
      widget.cropRect.left * size.width,
      widget.cropRect.top * size.height,
      widget.cropRect.right * size.width,
      widget.cropRect.bottom * size.height,
    );
    const hitRadius = 28.0;
    if ((local - r.topLeft).distance <= hitRadius) return _DragHandle.topLeft;
    if ((local - r.topRight).distance <= hitRadius) return _DragHandle.topRight;
    if ((local - r.bottomLeft).distance <= hitRadius) {
      return _DragHandle.bottomLeft;
    }
    if ((local - r.bottomRight).distance <= hitRadius) {
      return _DragHandle.bottomRight;
    }
    if (r.contains(local)) return _DragHandle.move;
    return _DragHandle.none;
  }

  void _onPanUpdate(DragUpdateDetails details, Size size) {
    if (_activeHandle == _DragHandle.none) return;
    final dx = details.delta.dx / size.width;
    final dy = details.delta.dy / size.height;
    final r = widget.cropRect;
    const minExtent = 0.15;

    Rect next;
    switch (_activeHandle) {
      case _DragHandle.topLeft:
        next = Rect.fromLTRB(
          (r.left + dx).clamp(0.0, r.right - minExtent),
          (r.top + dy).clamp(0.0, r.bottom - minExtent),
          r.right,
          r.bottom,
        );
      case _DragHandle.topRight:
        next = Rect.fromLTRB(
          r.left,
          (r.top + dy).clamp(0.0, r.bottom - minExtent),
          (r.right + dx).clamp(r.left + minExtent, 1.0),
          r.bottom,
        );
      case _DragHandle.bottomLeft:
        next = Rect.fromLTRB(
          (r.left + dx).clamp(0.0, r.right - minExtent),
          r.top,
          r.right,
          (r.bottom + dy).clamp(r.top + minExtent, 1.0),
        );
      case _DragHandle.bottomRight:
        next = Rect.fromLTRB(
          r.left,
          r.top,
          (r.right + dx).clamp(r.left + minExtent, 1.0),
          (r.bottom + dy).clamp(r.top + minExtent, 1.0),
        );
      case _DragHandle.move:
        final newLeft = (r.left + dx).clamp(0.0, 1.0 - r.width);
        final newTop = (r.top + dy).clamp(0.0, 1.0 - r.height);
        next = Rect.fromLTWH(newLeft, newTop, r.width, r.height);
      case _DragHandle.none:
        return;
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            _activeHandle = _hitTest(details.localPosition, size);
          },
          onPanUpdate: (details) => _onPanUpdate(details, size),
          onPanEnd: (_) => _activeHandle = _DragHandle.none,
          child: CustomPaint(
            painter: _CropOverlayPainter(
              cropRect: widget.cropRect,
              showGrid: true,
            ),
          ),
        );
      },
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const _CropOverlayPainter({
    required this.cropRect,
    required this.showGrid,
  });

  final Rect cropRect;
  final bool showGrid;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      cropRect.left * size.width,
      cropRect.top * size.height,
      cropRect.right * size.width,
      cropRect.bottom * size.height,
    );

    final dimPaint = Paint()..color = const Color(0x99000000);
    final outer = Path()..addRect(Offset.zero & size);
    final inner = Path()..addRect(rect);
    canvas.drawPath(
      Path.combine(PathOperation.difference, outer, inner),
      dimPaint,
    );

    final borderPaint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRect(rect, borderPaint);

    if (!showGrid) return;

    final gridPaint = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 0.6;
    for (var i = 1; i <= 2; i++) {
      final x = rect.left + (rect.width * i / 3);
      final y = rect.top + (rect.height * i / 3);
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), gridPaint);
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), gridPaint);
    }

    final handlePaint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    const arm = 16.0;
    for (final corner in [
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ]) {
      final sx = corner.dx == rect.left ? 1.0 : -1.0;
      final sy = corner.dy == rect.top ? 1.0 : -1.0;
      canvas.drawLine(corner, corner + Offset(arm * sx, 0), handlePaint);
      canvas.drawLine(corner, corner + Offset(0, arm * sy), handlePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect || oldDelegate.showGrid != showGrid;
  }
}
