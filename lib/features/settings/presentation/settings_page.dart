import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/constants/app_constants.dart';
import 'package:memories/core/theme/app_appearance.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';
import 'package:memories/core/widgets/app_background.dart';
import 'package:memories/core/widgets/memories_dialog.dart';
import 'package:memories/features/cloud_import/presentation/google_photos_import_page.dart';
import 'package:memories/features/settings/domain/update_info.dart';
import 'package:memories/features/settings/presentation/background_photo_picker_page.dart';
import 'package:memories/features/settings/presentation/grid_columns_controller.dart';
import 'package:memories/features/settings/presentation/update_controller.dart';
import 'package:memories/features/trash/presentation/trash_controller.dart';
import 'package:memories/features/trash/presentation/trash_page.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  String _appVersion = '0.1.0';
  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  Future<void> _loadPackageInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _appVersion = info.version);
    } catch (_) {
      // Keep fallback version in widget tests without platform channel.
    }
  }

  void _handleUpdateState(UpdateState? prev, UpdateState next) {
    if (!mounted) return;

    if (prev?.status == UpdateStatus.downloading &&
        next.status != UpdateStatus.downloading &&
        _sheetOpen) {
      _sheetOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }

    switch (next.status) {
      case UpdateStatus.offline:
        showMemoriesDialog<void>(
          context: context,
          title: 'Sin conexión',
          message: 'Necesitas conexión a internet para actualizar.',
          actions: [
            MemoriesDialogAction(
              label: 'Aceptar',
              isPrimary: true,
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(updateControllerProvider.notifier).resetToIdle();
              },
            ),
          ],
        );
      case UpdateStatus.upToDate:
        showMemoriesDialog<void>(
          context: context,
          title: 'Memories al día',
          message: 'Ya tienes la última versión instalada (v$_appVersion).',
          actions: [
            MemoriesDialogAction(
              label: 'Aceptar',
              isPrimary: true,
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(updateControllerProvider.notifier).resetToIdle();
              },
            ),
          ],
        );
      case UpdateStatus.available:
        final info = next.info;
        if (info != null) _showAvailableDialog(info);
      case UpdateStatus.downloading:
        if (!_sheetOpen) {
          _sheetOpen = true;
          _showDownloadSheet();
        }
      case UpdateStatus.readyToInstall:
        _triggerInstall();
      case UpdateStatus.error:
        showMemoriesDialog<void>(
          context: context,
          title: 'No se pudo actualizar',
          message: next.errorMessage ?? 'Ocurrió un error inesperado.',
          actions: [
            MemoriesDialogAction(
              label: 'Aceptar',
              isPrimary: true,
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(updateControllerProvider.notifier).resetToIdle();
              },
            ),
          ],
        );
      case UpdateStatus.idle:
      case UpdateStatus.checking:
        break;
    }
  }

  void _showAvailableDialog(UpdateInfo info) {
    final sizeMb = info.apkSizeBytes > 0
        ? ' (${(info.apkSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB)'
        : '';
    final notes = info.releaseNotes.isNotEmpty
        ? '\n\n${info.releaseNotes}'
        : '';
    showMemoriesDialog<void>(
      context: context,
      title: 'Memories ${info.latestTag} disponible',
      message: 'Hay una nueva versión lista para descargar$sizeMb.$notes',
      actions: [
        MemoriesDialogAction(
          label: 'Ahora no',
          onPressed: () {
            Navigator.of(context).pop();
            ref.read(updateControllerProvider.notifier).resetToIdle();
          },
        ),
        MemoriesDialogAction(
          label: 'Descargar',
          isPrimary: true,
          onPressed: () {
            Navigator.of(context).pop();
            ref.read(updateControllerProvider.notifier).downloadUpdate();
          },
        ),
      ],
    );
  }

  void _showDownloadSheet() {
    showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => const _DownloadProgressSheet(),
    ).whenComplete(() {
      _sheetOpen = false;
    });
  }

  Future<void> _triggerInstall() async {
    final controller = ref.read(updateControllerProvider.notifier);
    final allowed = await controller.canInstallPackages();
    if (!mounted) return;
    if (!allowed) {
      await showMemoriesDialog<void>(
        context: context,
        title: 'Permitir instalación',
        message:
            'Habilita "Instalar aplicaciones desconocidas" para Memories en Ajustes y vuelve aquí para completar la actualización.',
        actions: [
          MemoriesDialogAction(
            label: 'Cancelar',
            onPressed: () => Navigator.of(context).pop(),
          ),
          MemoriesDialogAction(
            label: 'Abrir ajustes',
            isPrimary: true,
            onPressed: () async {
              Navigator.of(context).pop();
              await controller.openInstallSettings();
            },
          ),
        ],
      );
      return;
    }
    await controller.installDownloadedApk();
  }

  Future<void> _clearThumbnailCache() async {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    try {
      final tempDir = await getTemporaryDirectory();
      final updatesDir = Directory('${tempDir.path}/updates');
      if (await updatesDir.exists()) {
        await updatesDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore temp folder cleanup failures.
    }
    if (!mounted) return;
    await showMemoriesDialog<void>(
      context: context,
      title: 'Caché limpiada',
      message: 'Se liberó la memoria de miniaturas.',
      actions: [
        MemoriesDialogAction(
          label: 'Aceptar',
          isPrimary: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Future<void> _pickBackgroundPhoto() async {
    final path = await Navigator.of(context).push<String>(
      CupertinoPageRoute<String>(
        builder: (_) => const BackgroundPhotoPickerPage(),
      ),
    );
    if (path != null && mounted) {
      await ref.read(appAppearanceProvider.notifier).setPhotoPath(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UpdateState>(updateControllerProvider, _handleUpdateState);
    final p = AppPalette.of(context);
    final appearance = ref.watch(appAppearanceProvider);
    final columns = ref.watch(gridColumnsProvider);
    final trashCount = ref.watch(trashItemsProvider).value?.length ?? 0;
    final updateState = ref.watch(updateControllerProvider);
    final isChecking = updateState.status == UpdateStatus.checking;
    final hasPendingInstall =
        updateState.status == UpdateStatus.readyToInstall &&
        updateState.downloadedApkPath != null;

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
          title: const Text('Ajustes'),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            _SectionLabel(title: 'APARIENCIA', palette: p),
            _GroupedCard(
              palette: p,
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tema',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: CupertinoSlidingSegmentedControl<AppThemeChoice>(
                          groupValue: appearance.choice,
                          backgroundColor: p.surface,
                          thumbColor: p.hairline,
                          onValueChanged: (choice) {
                            if (choice != null) {
                              ref
                                  .read(appAppearanceProvider.notifier)
                                  .setChoice(choice);
                            }
                          },
                          children: {
                            AppThemeChoice.dark: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Icon(
                                CupertinoIcons.moon_fill,
                                size: 18,
                                color: p.textPrimary,
                              ),
                            ),
                            AppThemeChoice.light: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Icon(
                                CupertinoIcons.sun_max_fill,
                                size: 18,
                                color: p.textPrimary,
                              ),
                            ),
                            AppThemeChoice.custom: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Icon(
                                Icons.palette_rounded,
                                size: 18,
                                color: p.textPrimary,
                              ),
                            ),
                          },
                        ),
                      ),
                      if (appearance.choice == AppThemeChoice.custom) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Fondo de la app',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: CupertinoSlidingSegmentedControl<
                            CustomBackgroundType
                          >(
                            groupValue: appearance.backgroundType,
                            backgroundColor: p.surface,
                            thumbColor: p.hairline,
                            onValueChanged: (type) {
                              if (type != null) {
                                ref
                                    .read(appAppearanceProvider.notifier)
                                    .setBackgroundType(type);
                              }
                            },
                            children: {
                              CustomBackgroundType.solid: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                ),
                                child: Text(
                                  'Sólido',
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              CustomBackgroundType.gradient: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                ),
                                child: Text(
                                  'Degradado',
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              CustomBackgroundType.photo: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 7,
                                ),
                                child: Text(
                                  'Foto',
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildCustomBackgroundPicker(p, appearance),
                      ],
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Columnas en grilla',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoSlidingSegmentedControl<int>(
                        groupValue: columns,
                        backgroundColor: p.surface,
                        thumbColor: p.hairline,
                        onValueChanged: (value) {
                          if (value != null) {
                            ref
                                .read(gridColumnsProvider.notifier)
                                .setColumns(value);
                          }
                        },
                        children: {
                          for (final c in const [3, 4, 5])
                            c: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Text(
                                '$c',
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SectionLabel(title: 'ALMACENAMIENTO', palette: p),
          _GroupedCard(
            palette: p,
            children: [
              _SettingsRow(
                palette: p,
                icon: CupertinoIcons.cloud_download,
                title: 'Importar desde Google Fotos',
                subtitle: 'Trae fotos de la nube o respaldos de Takeout',
                trailing: Icon(
                  CupertinoIcons.chevron_forward,
                  size: 16,
                  color: p.textSecondary,
                ),
                onTap: () {
                  Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => const GooglePhotosImportPage(),
                    ),
                  );
                },
              ),
              _SettingsRow(
                palette: p,
                icon: CupertinoIcons.trash,
                title: 'Papelera (30 días)',
                subtitle: trashCount == 0
                    ? 'Vacía'
                    : trashCount == 1
                    ? '1 elemento'
                    : '$trashCount elementos',
                trailing: Icon(
                  CupertinoIcons.chevron_forward,
                  size: 16,
                  color: p.textSecondary,
                ),
                onTap: () {
                  Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => const TrashPage(),
                    ),
                  );
                },
              ),
              _SettingsRow(
                palette: p,
                icon: CupertinoIcons.sparkles,
                title: 'Limpiar caché de miniaturas',
                subtitle: 'Libera la memoria RAM de miniaturas',
                trailing: Icon(
                  CupertinoIcons.chevron_forward,
                  size: 16,
                  color: p.textSecondary,
                ),
                onTap: _clearThumbnailCache,
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SectionLabel(title: 'APLICACIÓN', palette: p),
          _GroupedCard(
            palette: p,
            children: [
              _SettingsRow(
                palette: p,
                icon: CupertinoIcons.arrow_down_circle,
                title: hasPendingInstall
                    ? 'Instalar actualización'
                    : 'Actualizar',
                subtitle: hasPendingInstall
                    ? 'Toca para instalar Memories ${updateState.info?.latestTag ?? ''}'
                    : 'Versión $_appVersion',
                trailing: isChecking
                    ? CupertinoActivityIndicator(color: p.textSecondary)
                    : Icon(
                        CupertinoIcons.chevron_forward,
                        size: 16,
                        color: p.textSecondary,
                      ),
                onTap: isChecking
                    ? null
                    : hasPendingInstall
                    ? _triggerInstall
                    : () => ref
                          .read(updateControllerProvider.notifier)
                          .checkForUpdate(_appVersion),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _SectionLabel(title: 'ACERCA DE', palette: p),
          _GroupedCard(
            palette: p,
            children: [
              _SettingsRow(
                palette: p,
                icon: CupertinoIcons.doc_text,
                title: 'Licencia MIT',
                subtitle: 'Código abierto · ${AppConstants.repoOwner}/${AppConstants.repoName}',
                trailing: Icon(
                  CupertinoIcons.chevron_forward,
                  size: 16,
                  color: p.textSecondary,
                ),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: AppConstants.appName,
                  applicationVersion: _appVersion,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            'Hecho con Flutter + Rust · 100% offline',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildCustomBackgroundPicker(
    AppPalette p,
    AppAppearanceState appearance,
  ) {
    switch (appearance.backgroundType) {
      case CustomBackgroundType.solid:
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final color in kSolidBackgroundPresets)
              GestureDetector(
                onTap: () => ref
                    .read(appAppearanceProvider.notifier)
                    .setSolidColor(color.toARGB32()),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: appearance.solidColorValue == color.toARGB32()
                          ? p.textPrimary
                          : p.hairline,
                      width: appearance.solidColorValue == color.toARGB32()
                          ? 2.2
                          : 0.8,
                    ),
                  ),
                  child: appearance.solidColorValue == color.toARGB32()
                      ? Icon(
                          CupertinoIcons.checkmark,
                          size: 18,
                          color: color.computeLuminance() < 0.42
                              ? const Color(0xFFFFFFFF)
                              : const Color(0xFF000000),
                        )
                      : null,
                ),
              ),
          ],
        );
      case CustomBackgroundType.gradient:
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final preset in kGradientBackgroundPresets)
              GestureDetector(
                onTap: () => ref
                    .read(appAppearanceProvider.notifier)
                    .setGradient(preset.id),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: preset.colors,
                    ),
                    border: Border.all(
                      color: appearance.gradientId == preset.id
                          ? p.textPrimary
                          : p.hairline,
                      width: appearance.gradientId == preset.id ? 2.2 : 0.8,
                    ),
                  ),
                  child: appearance.gradientId == preset.id
                      ? Icon(
                          CupertinoIcons.checkmark,
                          size: 18,
                          color: preset.isDark
                              ? const Color(0xFFFFFFFF)
                              : const Color(0xFF000000),
                        )
                      : null,
                ),
              ),
          ],
        );
      case CustomBackgroundType.photo:
        final photoPath = appearance.photoPath;
        final hasPhoto = photoPath != null && File(photoPath).existsSync();
        return Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.hairline, width: 0.5),
                ),
                child: hasPhoto
                    ? Image.file(
                        File(photoPath),
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                      )
                    : Icon(
                        CupertinoIcons.photo,
                        size: 22,
                        color: p.textSecondary,
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                color: p.surface,
                borderRadius: BorderRadius.circular(12),
                onPressed: _pickBackgroundPhoto,
                child: Text(
                  hasPhoto ? 'Cambiar foto de fondo' : 'Elegir foto de la galería',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        );
    }
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.title, required this.palette});

  final String title;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Text(
        title,
        style: TextStyle(
          color: palette.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _GroupedCard extends StatelessWidget {
  const _GroupedCard({required this.palette, required this.children});

  final AppPalette palette;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.graphite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.hairline, width: 0.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1)
              Divider(height: 0.5, thickness: 0.5, color: palette.hairline),
          ],
        ],
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
  });

  final AppPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 21, color: palette.textPrimary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }
}

class _DownloadProgressSheet extends ConsumerWidget {
  const _DownloadProgressSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final state = ref.watch(updateControllerProvider);
    final pct = (state.progress * 100).round();
    final tag = state.info?.latestTag ?? '';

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
                      'Descargando Memories $tag',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '$pct%',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(1),
                child: LinearProgressIndicator(
                  value: state.progress > 0 ? state.progress : null,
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
                      .read(updateControllerProvider.notifier)
                      .cancelDownload(),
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
