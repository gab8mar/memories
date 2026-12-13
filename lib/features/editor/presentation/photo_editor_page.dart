import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/utils/rust_bridge_init.dart';
import 'package:memories/core/widgets/memories_dialog.dart';
import 'package:memories/features/editor/data/editor_export_service.dart';
import 'package:memories/features/editor/domain/edit_state.dart';
import 'package:memories/features/editor/presentation/shader_image_preview.dart';
import 'package:memories/src/rust/api/image_editor.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

enum _EditorToolTab { adjustments, crop, rotate, blur, removal }

enum _AdjustmentParam {
  brightness('Brillo', -1.0, 1.0),
  contrast('Contraste', -0.5, 1.0),
  exposure('Iluminación', -1.5, 1.5),
  sharpness('Nitidez', 0.0, 1.0);

  const _AdjustmentParam(this.label, this.min, this.max);

  final String label;
  final double min;
  final double max;
}

class PhotoEditorPage extends ConsumerStatefulWidget {
  const PhotoEditorPage({super.key, required this.asset});

  final AssetEntity asset;

  @override
  ConsumerState<PhotoEditorPage> createState() => _PhotoEditorPageState();
}

class _PhotoEditorPageState extends ConsumerState<PhotoEditorPage> {
  final List<File> _tempFiles = [];
  final List<File> _fileHistory = [];

  PhotoEditState _editState = const PhotoEditState();
  _EditorToolTab _activeTab = _EditorToolTab.adjustments;
  _AdjustmentParam _activeParam = _AdjustmentParam.brightness;
  File? _originalFile;
  File? _inputFile;
  Size _imageSize = const Size(1, 1);
  bool _loadingFile = true;
  bool _saving = false;
  String _processingLabel = 'Procesando con motor Rust...';
  String? _fileError;

  List<BrushStroke> _blurStrokes = [];
  List<BrushStroke> _removalStrokes = [];
  double _brushRadius = 0.065;
  double _blurStrength = 14.0;

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  @override
  void dispose() {
    for (final tempFile in _tempFiles) {
      try {
        if (tempFile.existsSync()) {
          tempFile.deleteSync();
        }
      } catch (_) {}
    }
    super.dispose();
  }

  List<MaskStroke> _mapStrokesToRawImage(List<BrushStroke> strokes) {
    final quarters = _editState.rotationQuarters % 4;
    final rad = -(_editState.straightenDegrees * math.pi / 180.0);
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    final isSwapped = quarters.isOdd;
    final rawW = _imageSize.width > 0 ? _imageSize.width : 1.0;
    final rawH = _imageSize.height > 0 ? _imageSize.height : 1.0;
    final orientedW = isSwapped ? rawH : rawW;
    final orientedH = isSwapped ? rawW : rawH;
    final hasStraighten = _editState.straightenDegrees.abs() > 0.05;

    return strokes.map((stroke) {
      final flat = Float32List(stroke.points.length * 2);
      for (var i = 0; i < stroke.points.length; i++) {
        var dx = stroke.points[i].dx;
        var dy = stroke.points[i].dy;

        if (hasStraighten) {
          final cx = (dx - 0.5) * orientedW;
          final cy = (dy - 0.5) * orientedH;
          final rx = cx * cosA - cy * sinA;
          final ry = cx * sinA + cy * cosA;
          dx = (rx / orientedW + 0.5).clamp(0.0, 1.0);
          dy = (ry / orientedH + 0.5).clamp(0.0, 1.0);
        }

        double rawX;
        double rawY;
        switch (quarters) {
          case 1:
            rawX = dy;
            rawY = 1.0 - dx;
          case 2:
            rawX = 1.0 - dx;
            rawY = 1.0 - dy;
          case 3:
            rawX = 1.0 - dy;
            rawY = dx;
          default:
            rawX = dx;
            rawY = dy;
        }
        flat[i * 2] = rawX.clamp(0.0, 1.0);
        flat[i * 2 + 1] = rawY.clamp(0.0, 1.0);
      }
      return MaskStroke(points: flat, radius: stroke.radiusNormalized);
    }).toList();
  }

  Future<void> _applySelectiveBlur() async {
    final file = _inputFile;
    if (file == null || _saving || _blurStrokes.isEmpty) return;

    setState(() {
      _saving = true;
      _processingLabel = 'Aplicando desenfoque...';
    });

    try {
      await ensureRustInitialized();
      final tempDir = await getTemporaryDirectory();
      final ext = file.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
      final outPath =
          '${tempDir.path}/memories_blur_${DateTime.now().millisecondsSinceEpoch}.$ext';

      await applySelectiveBlur(
        inputPath: file.path,
        outputPath: outPath,
        strokes: _mapStrokesToRawImage(_blurStrokes),
        blurRadius: _blurStrength,
        quality: 94,
      );

      final outFile = File(outPath);
      _tempFiles.add(outFile);
      if (!mounted) return;
      setState(() {
        _fileHistory.add(file);
        _inputFile = outFile;
        _blurStrokes = [];
        _saving = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMemoriesDialog<void>(
        context: context,
        title: 'No se pudo desenfocar',
        message: friendlyErrorMessage(
          e,
          fallback: 'No se pudo aplicar el desenfoque selectivo.',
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

  Future<void> _applyObjectRemoval() async {
    final file = _inputFile;
    if (file == null || _saving || _removalStrokes.isEmpty) return;

    setState(() {
      _saving = true;
      _processingLabel = 'Removiendo selección...';
    });

    try {
      await ensureRustInitialized();
      final tempDir = await getTemporaryDirectory();
      final ext = file.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
      final outPath =
          '${tempDir.path}/memories_inpaint_${DateTime.now().millisecondsSinceEpoch}.$ext';

      await removeObjectInpaint(
        inputPath: file.path,
        outputPath: outPath,
        strokes: _mapStrokesToRawImage(_removalStrokes),
        quality: 94,
      );

      final outFile = File(outPath);
      _tempFiles.add(outFile);
      if (!mounted) return;
      setState(() {
        _fileHistory.add(file);
        _inputFile = outFile;
        _removalStrokes = [];
        _saving = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMemoriesDialog<void>(
        context: context,
        title: 'No se pudo remover',
        message: friendlyErrorMessage(
          e,
          fallback: 'No se pudo remover el objeto seleccionado.',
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

  Future<void> _loadFile() async {
    try {
      final file = await widget.asset.file;
      if (!mounted) return;
      if (file == null || !await file.exists()) {
        setState(() {
          _loadingFile = false;
          _fileError = 'No se pudo acceder al archivo original.';
        });
        return;
      }
      setState(() {
        _originalFile = file;
        _inputFile = file;
        _loadingFile = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingFile = false;
        _fileError = friendlyErrorMessage(
          e,
          fallback: 'No se pudo abrir la imagen.',
        );
      });
    }
  }

  double get _currentAdjustmentValue => switch (_activeParam) {
    _AdjustmentParam.brightness => _editState.brightness,
    _AdjustmentParam.contrast => _editState.contrast,
    _AdjustmentParam.exposure => _editState.exposure,
    _AdjustmentParam.sharpness => _editState.sharpness,
  };

  void _updateCurrentAdjustment(double value) {
    setState(() {
      _editState = switch (_activeParam) {
        _AdjustmentParam.brightness => _editState.copyWith(brightness: value),
        _AdjustmentParam.contrast => _editState.copyWith(contrast: value),
        _AdjustmentParam.exposure => _editState.copyWith(exposure: value),
        _AdjustmentParam.sharpness => _editState.copyWith(sharpness: value),
      };
    });
  }

  void _selectCropPreset(CropPreset preset) {
    HapticFeedback.selectionClick();
    final isSwapped = _editState.rotationQuarters.isOdd;
    final w = isSwapped ? _imageSize.height : _imageSize.width;
    final h = isSwapped ? _imageSize.width : _imageSize.height;
    final aspect = h > 0 ? w / h : 1.0;

    setState(() {
      _editState = _editState.copyWith(
        cropPreset: preset,
        cropRect: PhotoEditState.computeCenteredCrop(preset, aspect),
      );
    });
  }

  Future<void> _onSavePressed() async {
    final file = _inputFile;
    if (file == null || _saving) return;

    await showMemoriesDialog<void>(
      context: context,
      title: 'Guardar cambios',
      message:
          '¿Deseas sobrescribir la imagen original o guardarla como una copia nueva?',
      actions: [
        MemoriesDialogAction(
          label: 'Cancelar',
          onPressed: () => Navigator.of(context).pop(),
        ),
        MemoriesDialogAction(
          label: 'Guardar como copia nueva',
          isPrimary: true,
          onPressed: () {
            Navigator.of(context).pop();
            _executeExport(overwriteOriginal: false);
          },
        ),
        MemoriesDialogAction(
          label: 'Sobrescribir original',
          onPressed: () {
            Navigator.of(context).pop();
            _executeExport(overwriteOriginal: true);
          },
        ),
      ],
    );
  }

  Future<void> _executeExport({required bool overwriteOriginal}) async {
    final file = _inputFile;
    if (file == null) return;
    setState(() {
      _saving = true;
      _processingLabel = 'Procesando con motor Rust...';
    });
    try {
      await ref.read(editorExportServiceProvider).exportEdited(
        asset: widget.asset,
        inputFile: file,
        originalFile: _originalFile,
        editState: _editState,
        overwriteOriginal: overwriteOriginal,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMemoriesDialog<void>(
        context: context,
        title: 'No se pudo guardar',
        message: friendlyErrorMessage(
          e,
          fallback: 'No se pudo guardar la imagen editada.',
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
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _buildTopBar(),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: _loadingFile
                        ? const Center(
                            child: CupertinoActivityIndicator(
                              color: Color(0xFFFFFFFF),
                            ),
                          )
                        : _fileError != null
                        ? Center(
                            child: Text(
                              _fileError!,
                              style: const TextStyle(
                                color: Color(0xFF8E8E93),
                                fontSize: 14,
                              ),
                            ),
                          )
                        : Stack(
                            children: [
                              Positioned.fill(
                                child: ShaderImagePreview(
                                  imageFile: _inputFile!,
                                  editState: _editState,
                                  showCropOverlay:
                                      _activeTab == _EditorToolTab.crop,
                                  showBrushOverlay:
                                      _activeTab == _EditorToolTab.blur ||
                                      _activeTab == _EditorToolTab.removal,
                                  brushStrokes:
                                      _activeTab == _EditorToolTab.blur
                                      ? _blurStrokes
                                      : _removalStrokes,
                                  brushRadiusNormalized: _brushRadius,
                                  onBrushStrokeAdded: (stroke) {
                                    setState(() {
                                      if (_activeTab == _EditorToolTab.blur) {
                                        _blurStrokes = [
                                          ..._blurStrokes,
                                          stroke,
                                        ];
                                      } else if (_activeTab ==
                                          _EditorToolTab.removal) {
                                        _removalStrokes = [
                                          ..._removalStrokes,
                                          stroke,
                                        ];
                                      }
                                    });
                                  },
                                  onImageLoaded: (size) => _imageSize = size,
                                  onCropRectChanged: (rect) {
                                    setState(() {
                                      _editState = _editState.copyWith(
                                        cropPreset: CropPreset.free,
                                        cropRect: rect,
                                      );
                                    });
                                  },
                                ),
                              ),
                              if (_activeTab == _EditorToolTab.blur ||
                                  _activeTab == _EditorToolTab.removal)
                                Positioned(
                                  top: 8,
                                  left: 16,
                                  right: 16,
                                  child: IgnorePointer(
                                    child: Center(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xCC1C1C1E),
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          border: Border.all(
                                            color: const Color(0x44FF3B30),
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Text(
                                          _activeTab == _EditorToolTab.blur
                                              ? 'Selecciona con el dedo lo que quieres que se mantenga enfocado'
                                              : 'Pinta con el dedo el objeto que quieres remover',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Color(0xFFFFFFFF),
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
                _buildToolControls(),
              ],
            ),
            if (_saving)
              ColoredBox(
                color: const Color(0xB3000000),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 18,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1C1E),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFF2C2C2E),
                        width: 0.5,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CupertinoActivityIndicator(
                          color: Color(0xFFFFFFFF),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _processingLabel,
                          style: const TextStyle(
                            color: Color(0xFFFFFFFF),
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final hasFileChanges =
        _originalFile != null && _inputFile?.path != _originalFile?.path;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text(
              'Cancelar',
              style: TextStyle(color: Color(0xFF8E8E93), fontSize: 15),
            ),
          ),
          const Spacer(),
          if (_editState.isModified || hasFileChanges)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _editState = const PhotoEditState();
                      _blurStrokes = [];
                      _removalStrokes = [];
                      _fileHistory.clear();
                      if (_originalFile != null) {
                        _inputFile = _originalFile;
                      }
                    }),
              child: const Text(
                'Restablecer',
                style: TextStyle(color: Color(0xFF8E8E93), fontSize: 14),
              ),
            ),
          const Spacer(),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(18),
            onPressed: (_saving || _inputFile == null) ? null : _onSavePressed,
            child: const Text(
              'Guardar',
              style: TextStyle(
                color: Color(0xFF000000),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolControls() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF121212),
        border: Border(
          top: BorderSide(color: Color(0xFF2C2C2E), width: 0.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_activeTab == _EditorToolTab.adjustments) _buildAdjustmentsPanel(),
          if (_activeTab == _EditorToolTab.crop) _buildCropPanel(),
          if (_activeTab == _EditorToolTab.rotate) _buildRotatePanel(),
          if (_activeTab == _EditorToolTab.blur) _buildBlurPanel(),
          if (_activeTab == _EditorToolTab.removal) _buildRemovalPanel(),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ToolTabButton(
                  icon: CupertinoIcons.slider_horizontal_3,
                  label: 'Ajustes',
                  selected: _activeTab == _EditorToolTab.adjustments,
                  onTap: () => setState(
                    () => _activeTab = _EditorToolTab.adjustments,
                  ),
                ),
              ),
              Expanded(
                child: _ToolTabButton(
                  icon: CupertinoIcons.crop,
                  label: 'Recorte',
                  selected: _activeTab == _EditorToolTab.crop,
                  onTap: () => setState(() => _activeTab = _EditorToolTab.crop),
                ),
              ),
              Expanded(
                child: _ToolTabButton(
                  icon: CupertinoIcons.rotate_right,
                  label: 'Rotación',
                  selected: _activeTab == _EditorToolTab.rotate,
                  onTap: () => setState(() => _activeTab = _EditorToolTab.rotate),
                ),
              ),
              Expanded(
                child: _ToolTabButton(
                  icon: CupertinoIcons.drop_fill,
                  label: 'Desenfocar',
                  selected: _activeTab == _EditorToolTab.blur,
                  onTap: () => setState(() => _activeTab = _EditorToolTab.blur),
                ),
              ),
              Expanded(
                child: _ToolTabButton(
                  icon: CupertinoIcons.wand_stars,
                  label: 'Remover',
                  selected: _activeTab == _EditorToolTab.removal,
                  onTap: () => setState(() => _activeTab = _EditorToolTab.removal),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAdjustmentsPanel() {
    final val = _currentAdjustmentValue;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final param in _AdjustmentParam.values)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _activeParam = param);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _activeParam == param
                            ? const Color(0xFFFFFFFF)
                            : const Color(0xFF1C1C1E),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFF2C2C2E),
                          width: 0.5,
                        ),
                      ),
                      child: Text(
                        param.label,
                        style: TextStyle(
                          color: _activeParam == param
                              ? const Color(0xFF000000)
                              : const Color(0xFFFFFFFF),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                ),
                child: Slider(
                  value: val.clamp(_activeParam.min, _activeParam.max),
                  min: _activeParam.min,
                  max: _activeParam.max,
                  activeColor: const Color(0xFFFFFFFF),
                  inactiveColor: const Color(0xFF2C2C2E),
                  onChanged: _updateCurrentAdjustment,
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: Text(
                (val * 100).round().toString(),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  color: Color(0xFF8E8E93),
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCropPanel() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final preset in CropPreset.values)
            GestureDetector(
              onTap: () => _selectCropPreset(preset),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: _editState.cropPreset == preset
                      ? const Color(0xFFFFFFFF)
                      : const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: const Color(0xFF2C2C2E),
                    width: 0.5,
                  ),
                ),
                child: Text(
                  preset.label,
                  style: TextStyle(
                    color: _editState.cropPreset == preset
                        ? const Color(0xFF000000)
                        : const Color(0xFFFFFFFF),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRotatePanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(16),
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _editState = _editState.copyWith(
                    rotationQuarters: (_editState.rotationQuarters + 1) % 4,
                  );
                });
              },
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.rotate_right,
                    size: 16,
                    color: Color(0xFFFFFFFF),
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Rotar 90°',
                    style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 13),
                  ),
                ],
              ),
            ),
            Text(
              '${_editState.straightenDegrees.toStringAsFixed(1)}°',
              style: const TextStyle(
                color: Color(0xFF8E8E93),
                fontSize: 13,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          ),
          child: Slider(
            value: _editState.straightenDegrees,
            min: -45,
            max: 45,
            activeColor: const Color(0xFFFFFFFF),
            inactiveColor: const Color(0xFF2C2C2E),
            onChanged: (deg) {
              setState(() {
                _editState = _editState.copyWith(straightenDegrees: deg);
              });
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBrushSlider({required String label, required double value, required double min, required double max, required ValueChanged<double> onChanged}) {
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 12.5),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              activeColor: const Color(0xFFFFFFFF),
              inactiveColor: const Color(0xFF2C2C2E),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBrushActionRow({
    required bool hasStrokes,
    required String applyLabel,
    required VoidCallback onUndoStroke,
    required VoidCallback onClearStrokes,
    required VoidCallback onApply,
  }) {
    final canUndoFile = !hasStrokes && _fileHistory.isNotEmpty;
    return Row(
      children: [
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(16),
          onPressed: (_saving || (!hasStrokes && !canUndoFile))
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  if (hasStrokes) {
                    onUndoStroke();
                  } else if (canUndoFile) {
                    setState(() {
                      _inputFile = _fileHistory.removeLast();
                    });
                  }
                },
          child: const Text(
            'Deshacer',
            style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 13),
          ),
        ),
        const SizedBox(width: 8),
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(16),
          onPressed: (_saving || !hasStrokes)
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onClearStrokes();
                },
          child: const Text(
            'Limpiar',
            style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 13),
          ),
        ),
        const Spacer(),
        CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          borderRadius: BorderRadius.circular(18),
          color: const Color(0xFFFFFFFF),
          disabledColor: const Color(0xFF2C2C2E),
          onPressed: (_saving || !hasStrokes) ? null : onApply,
          child: Text(
            applyLabel,
            style: TextStyle(
              color: hasStrokes
                  ? const Color(0xFF000000)
                  : const Color(0xFF8E8E93),
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBlurPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildBrushSlider(
          label: 'Pincel',
          value: _brushRadius,
          min: 0.02,
          max: 0.15,
          onChanged: (v) => setState(() => _brushRadius = v),
        ),
        _buildBrushSlider(
          label: 'Desenfoque',
          value: _blurStrength,
          min: 4.0,
          max: 28.0,
          onChanged: (v) => setState(() => _blurStrength = v),
        ),
        const SizedBox(height: 6),
        _buildBrushActionRow(
          hasStrokes: _blurStrokes.isNotEmpty,
          applyLabel: 'Aplicar desenfoque',
          onUndoStroke: () => setState(() {
            _blurStrokes = _blurStrokes.sublist(0, _blurStrokes.length - 1);
          }),
          onClearStrokes: () => setState(() => _blurStrokes = []),
          onApply: _applySelectiveBlur,
        ),
      ],
    );
  }

  Widget _buildRemovalPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildBrushSlider(
          label: 'Pincel',
          value: _brushRadius,
          min: 0.02,
          max: 0.15,
          onChanged: (v) => setState(() => _brushRadius = v),
        ),
        const SizedBox(height: 8),
        _buildBrushActionRow(
          hasStrokes: _removalStrokes.isNotEmpty,
          applyLabel: 'Remover objeto',
          onUndoStroke: () => setState(() {
            _removalStrokes = _removalStrokes.sublist(
              0,
              _removalStrokes.length - 1,
            );
          }),
          onClearStrokes: () => setState(() => _removalStrokes = []),
          onApply: _applyObjectRemoval,
        ),
      ],
    );
  }
}

class _ToolTabButton extends StatelessWidget {
  const _ToolTabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? const Color(0xFFFFFFFF) : const Color(0xFF8E8E93);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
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
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
