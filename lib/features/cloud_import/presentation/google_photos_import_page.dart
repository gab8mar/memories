import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/widgets/app_background.dart';
import 'package:memories/features/cloud_import/domain/import_state.dart';
import 'package:memories/features/cloud_import/presentation/cloud_import_controller.dart';

class GooglePhotosImportPage extends ConsumerWidget {
  const GooglePhotosImportPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final importState = ref.watch(cloudImportControllerProvider);
    final isBusy =
        importState.status == ImportStatus.picking ||
        importState.status == ImportStatus.importing;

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
          title: const Text('Importar de Google Fotos'),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.graphite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.hairline, width: 0.5),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    CupertinoIcons.info_circle,
                    size: 20,
                    color: p.textSecondary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Las fotos y videos importados se guardan localmente en '
                      'tu dispositivo conservando su fecha original para que '
                      'funcionen 100% offline en Memories.',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            _SectionLabel(title: 'IMPORTAR AHORA', palette: p),
            _GroupedCard(
              palette: p,
              children: [
                _ImportActionRow(
                  palette: p,
                  icon: CupertinoIcons.cloud_download,
                  title: 'Elegir desde Google Fotos',
                  subtitle:
                      'Abre el selector de Android con tu nube de Google Fotos',
                  enabled: !isBusy,
                  onTap: () => ref
                      .read(cloudImportControllerProvider.notifier)
                      .importFromGooglePhotos(),
                ),
                _ImportActionRow(
                  palette: p,
                  icon: CupertinoIcons.archivebox,
                  title: 'Importar respaldo de Google Takeout (.zip)',
                  subtitle:
                      'Restaura miles de fotos y videos con fechas originales',
                  enabled: !isBusy,
                  onTap: () => ref
                      .read(cloudImportControllerProvider.notifier)
                      .importFromTakeoutZips(),
                ),
              ],
            ),
            const SizedBox(height: 22),
            _SectionLabel(title: 'DESDE LA APP DE GOOGLE FOTOS', palette: p),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.graphite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.hairline, width: 0.5),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    CupertinoIcons.share,
                    size: 20,
                    color: p.textPrimary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'También puedes abrir Google Fotos, seleccionar las '
                      'fotos o videos que quieras, tocar Compartir y elegir '
                      'Memories para guardarlos aquí.',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 13.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            _SectionLabel(title: '¿CÓMO OBTENER UN RESPALDO?', palette: p),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.graphite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.hairline, width: 0.5),
              ),
              child: Text(
                'Si formateaste tu celular y quieres recuperar toda tu '
                'biblioteca de golpe:\n'
                '1. Ve a takeout.google.com desde tu navegador.\n'
                '2. Selecciona solo "Google Fotos" y descarga los archivos .zip.\n'
                '3. Toca "Importar respaldo de Google Takeout (.zip)" arriba y '
                'elige los archivos descargados.',
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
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

class _ImportActionRow extends StatelessWidget {
  const _ImportActionRow({
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onTap,
  });

  final AppPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.5,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 22, color: palette.textPrimary),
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
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 16,
                color: palette.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
