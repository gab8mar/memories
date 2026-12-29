import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/widgets/memories_dialog.dart';
import 'package:memories/features/cloud_import/domain/import_state.dart';
import 'package:memories/features/cloud_import/presentation/cloud_import_controller.dart';

class CloudImportHost extends ConsumerStatefulWidget {
  const CloudImportHost({
    super.key,
    required this.child,
    this.checkPendingOnStart = true,
  });

  final Widget child;
  final bool checkPendingOnStart;

  @override
  ConsumerState<CloudImportHost> createState() => _CloudImportHostState();
}

class _CloudImportHostState extends ConsumerState<CloudImportHost> {
  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    if (widget.checkPendingOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(cloudImportControllerProvider.notifier).checkPendingSharedImport();
      });
    }
  }

  void _handleImportState(CloudImportState? prev, CloudImportState next) {
    if (!mounted) return;

    if (prev?.status == ImportStatus.importing &&
        next.status != ImportStatus.importing &&
        _sheetOpen) {
      _sheetOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }

    switch (next.status) {
      case ImportStatus.importing:
        if (!_sheetOpen) {
          _sheetOpen = true;
          _showProgressSheet();
        }
      case ImportStatus.completed:
        if (next.cancelled && next.imported == 0 && next.skipped == 0 && next.failed == 0) {
          ref.read(cloudImportControllerProvider.notifier).resetToIdle();
          return;
        }
        _showCompletionDialog(next);
      case ImportStatus.error:
        showMemoriesDialog<void>(
          context: context,
          title: 'No se pudo importar',
          message: next.errorMessage ?? 'Ocurrió un error inesperado.',
          actions: [
            MemoriesDialogAction(
              label: 'Aceptar',
              isPrimary: true,
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(cloudImportControllerProvider.notifier).resetToIdle();
              },
            ),
          ],
        );
      case ImportStatus.idle:
      case ImportStatus.picking:
        break;
    }
  }

  void _showProgressSheet() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => const ImportProgressSheet(),
    ).whenComplete(() {
      _sheetOpen = false;
    });
  }

  void _showCompletionDialog(CloudImportState state) {
    final title = state.cancelled
        ? 'Importación cancelada'
        : state.empty
        ? 'Sin archivos compatibles'
        : 'Importación completada';

    final String message;
    if (state.empty) {
      message =
          'No se encontraron fotos ni videos compatibles en el archivo seleccionado.';
    } else {
      final parts = <String>[];
      if (state.imported == 1) {
        parts.add('1 elemento guardado en tu dispositivo');
      } else if (state.imported > 1) {
        parts.add('${state.imported} elementos guardados en tu dispositivo');
      }
      if (state.skipped == 1) {
        parts.add('1 omitido (ya existía)');
      } else if (state.skipped > 1) {
        parts.add('${state.skipped} omitidos (ya existían)');
      }
      if (state.failed == 1) {
        parts.add('1 no se pudo importar');
      } else if (state.failed > 1) {
        parts.add('${state.failed} no se pudieron importar');
      }
      message = parts.isEmpty
          ? 'No se importaron elementos.'
          : '${parts.join('\n')}.';
    }

    showMemoriesDialog<void>(
      context: context,
      title: title,
      message: message,
      actions: [
        MemoriesDialogAction(
          label: 'Aceptar',
          isPrimary: true,
          onPressed: () {
            Navigator.of(context).pop();
            ref.read(cloudImportControllerProvider.notifier).resetToIdle();
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CloudImportState>(
      cloudImportControllerProvider,
      _handleImportState,
    );
    return widget.child;
  }
}

class ImportProgressSheet extends ConsumerWidget {
  const ImportProgressSheet({super.key});

  String _titleForSource(ImportSource source) {
    switch (source) {
      case ImportSource.takeout:
        return 'Restaurando Google Takeout';
      case ImportSource.share:
        return 'Guardando desde Google Fotos';
      case ImportSource.picker:
        return 'Importando desde Google Fotos';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final state = ref.watch(cloudImportControllerProvider);
    final counterText = state.total > 0
        ? '${state.processed}/${state.total}'
        : 'Preparando...';

    return PopScope(
      canPop: false,
      child: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
          decoration: BoxDecoration(
            color: p.graphite,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.hairline, width: 0.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _titleForSource(state.source),
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    counterText,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              if (state.currentName.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  state.currentName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(1),
                child: LinearProgressIndicator(
                  value: state.progress,
                  minHeight: 2,
                  backgroundColor: p.hairline,
                  valueColor: AlwaysStoppedAnimation<Color>(p.accent),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  onPressed: () => ref
                      .read(cloudImportControllerProvider.notifier)
                      .cancelImport(),
                  child: Text(
                    'Cancelar',
                    style: TextStyle(color: p.textSecondary, fontSize: 14),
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
