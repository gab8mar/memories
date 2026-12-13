import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/core/widgets/memories_dialog.dart';
import 'package:memories/features/editor/data/ai_editor_service.dart';
import 'package:memories/features/editor/data/editor_export_service.dart';
import 'package:memories/features/editor/domain/edit_state.dart';
import 'package:memories/features/editor/presentation/shader_image_preview.dart';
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
  final AiEditorService _aiEditorService = AiEditorService();
  final TextEditingController _removalPromptController =
      TextEditingController();
  final List<File> _aiTempFiles = [];

  PhotoEditState _editState = const PhotoEditState();
  _EditorToolTab _activeTab = _EditorToolTab.adjustments;
  _AdjustmentParam _activeParam = _AdjustmentParam.brightness;
  File? _originalFile;
  File? _inputFile;
  Size _imageSize = const Size(1, 1);
  bool _loadingFile = true;
  bool _saving = false;
  bool _processingAi = false;
  String? _fileError;

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  @override
  void dispose() {
    _removalPromptController.dispose();
    for (final tempFile in _aiTempFiles) {
      try {
        if (tempFile.existsSync()) {
          tempFile.deleteSync();
        }
      } catch (_) {}
    }
    super.dispose();
  }

  Future<void> _applyAiEffect(String prompt) async {
    final file = _inputFile;
    if (file == null || _saving) return;
    setState(() {
      _saving = true;
      _processingAi = true;
    });
    try {
      final result = await _aiEditorService.processImage(
        imageFile: file,
        prompt: prompt,
      );
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(
        '${tempDir.path}/memories_ai_${DateTime.now().millisecondsSinceEpoch}.${result.extension}',
      );
      await tempFile.writeAsBytes(result.bytes);
      _aiTempFiles.add(tempFile);

      if (!mounted) return;
      setState(() {
        _inputFile = tempFile;
        _saving = false;
        _processingAi = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _processingAi = false;
      });
      showMemoriesDialog<void>(
        context: context,
        title: 'Error de IA',
        message: friendlyErrorMessage(
          e,
          fallback: 'No se pudo procesar la imagen con IA.',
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
    setState(() => _saving = true);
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
                        : ShaderImagePreview(
                            imageFile: _inputFile!,
                            editState: _editState,
                            showCropOverlay: _activeTab == _EditorToolTab.crop,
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
                          _processingAi
                              ? 'Procesando con IA...'
                              : 'Procesando con motor Rust...',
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
    final hasAiChanges =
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
          if (_editState.isModified || hasAiChanges)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _editState = const PhotoEditState();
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
                  icon: CupertinoIcons.trash,
                  label: 'Eliminar',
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

  Widget _buildBlurPanel() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        borderRadius: BorderRadius.circular(18),
        color: const Color(0xFFFFFFFF),
        onPressed: _saving
            ? null
            : () => _applyAiEffect(
                'Aplica un desenfoque artístico natural (bokeh) únicamente al fondo de esta imagen, manteniendo al sujeto principal perfectamente enfocado y nítido.',
              ),
        child: const Text(
          'Aplicar desenfoque',
          style: TextStyle(
            color: Color(0xFF000000),
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildRemovalPanel() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CupertinoTextField(
            controller: _removalPromptController,
            placeholder: 'Describe qué eliminar (opcional)...',
            placeholderStyle: const TextStyle(
              color: Color(0xFF8E8E93),
              fontSize: 13.5,
            ),
            style: const TextStyle(
              color: Color(0xFFFFFFFF),
              fontSize: 13.5,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF2C2C2E),
                width: 0.5,
              ),
            ),
          ),
          const SizedBox(height: 10),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            borderRadius: BorderRadius.circular(18),
            color: const Color(0xFFFFFFFF),
            onPressed: _saving
                ? null
                : () {
                    final target = _removalPromptController.text.trim();
                    final prompt = target.isEmpty
                        ? 'Elimina los objetos no deseados o distracciones del fondo de esta imagen y completa el fondo de manera natural y coherente.'
                        : 'Elimina "$target" de esta imagen y completa el fondo de manera natural y coherente manteniendo intacto el resto de la foto.';
                    _applyAiEffect(prompt);
                  },
            child: const Text(
              'Eliminar objetos',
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
