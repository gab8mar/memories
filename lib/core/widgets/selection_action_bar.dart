import 'dart:ui';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';

class SelectionHeaderSliver extends StatelessWidget {
  const SelectionHeaderSliver({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.onCancel,
    required this.onToggleAll,
  });

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onCancel;
  final VoidCallback onToggleAll;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final label = selectedCount == 1
        ? '1 seleccionado'
        : '$selectedCount seleccionados';

    return SliverToBoxAdapter(
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Row(
            children: [
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                onPressed: onCancel,
                child: Text(
                  'Cancelar',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                onPressed: onToggleAll,
                child: Text(
                  allSelected ? 'Ninguno' : 'Todo',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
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

class SelectionBottomBar extends StatelessWidget {
  const SelectionBottomBar({
    super.key,
    required this.enabled,
    required this.onShare,
    required this.onFavorite,
    required this.onMove,
    required this.onDelete,
  });

  final bool enabled;
  final VoidCallback onShare;
  final VoidCallback onFavorite;
  final VoidCallback onMove;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                color: p.graphite.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: p.hairline, width: 0.5),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _SelectionBarButton(
                      icon: CupertinoIcons.share,
                      label: 'Compartir',
                      palette: p,
                      enabled: enabled,
                      onTap: onShare,
                    ),
                  ),
                  Expanded(
                    child: _SelectionBarButton(
                      icon: CupertinoIcons.heart,
                      label: 'Favorito',
                      palette: p,
                      enabled: enabled,
                      onTap: onFavorite,
                    ),
                  ),
                  Expanded(
                    child: _SelectionBarButton(
                      icon: CupertinoIcons.folder,
                      label: 'Mover',
                      palette: p,
                      enabled: enabled,
                      onTap: onMove,
                    ),
                  ),
                  Expanded(
                    child: _SelectionBarButton(
                      icon: CupertinoIcons.trash,
                      label: 'Eliminar',
                      palette: p,
                      enabled: enabled,
                      onTap: onDelete,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectionBarButton extends StatelessWidget {
  const _SelectionBarButton({
    required this.icon,
    required this.label,
    required this.palette,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final AppPalette palette;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? palette.textPrimary : palette.textSecondary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled
          ? () {
              HapticFeedback.selectionClick();
              onTap();
            }
          : null,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 21, color: color),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> showMoveToAlbumSheet(
  BuildContext context,
  List<String> albumNames,
) {
  final p = AppPalette.of(context);
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.65,
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: p.graphite,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: p.hairline, width: 0.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: p.hairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Mover a álbum',
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                final created = await _askNewAlbumName(sheetContext, p);
                if (created != null && sheetContext.mounted) {
                  Navigator.of(sheetContext).pop(created);
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.hairline, width: 0.5),
                ),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.folder_badge_plus,
                      size: 20,
                      color: p.textPrimary,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Nueva carpeta...',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (albumNames.isNotEmpty) ...[
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: albumNames.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 0.5,
                    thickness: 0.5,
                    color: p.hairline,
                  ),
                  itemBuilder: (_, index) {
                    final name = albumNames[index];
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(sheetContext).pop(name),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 13,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              CupertinoIcons.folder,
                              size: 19,
                              color: p.textSecondary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Icon(
                              CupertinoIcons.chevron_forward,
                              size: 16,
                              color: p.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

Future<String?> _askNewAlbumName(BuildContext context, AppPalette p) {
  final controller = TextEditingController();
  return showCupertinoDialog<String>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: Text(
        'Nueva carpeta',
        style: TextStyle(color: p.textPrimary, fontSize: 17),
      ),
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: CupertinoTextField(
          controller: controller,
          autofocus: true,
          placeholder: 'Ej. Documentos, Viaje...',
          style: TextStyle(color: p.textPrimary),
          placeholderStyle: TextStyle(color: p.textSecondary),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.hairline, width: 0.5),
          ),
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text('Cancelar', style: TextStyle(color: p.textSecondary)),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () {
            final text = controller.text.trim();
            Navigator.of(dialogContext).pop(text.isEmpty ? null : text);
          },
          child: Text(
            'Mover aquí',
            style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
