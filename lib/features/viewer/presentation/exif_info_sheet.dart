import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/utils/date_formatters.dart';
import 'package:photo_manager/photo_manager.dart';

Future<void> showExifInfoSheet(BuildContext context, AssetEntity asset) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _ExifInfoSheet(asset: asset),
  );
}

class _ExifInfoSheet extends StatefulWidget {
  const _ExifInfoSheet({required this.asset});

  final AssetEntity asset;

  @override
  State<_ExifInfoSheet> createState() => _ExifInfoSheetState();
}

class _ExifInfoSheetState extends State<_ExifInfoSheet> {
  String _fileSize = 'Calculando...';
  String _filePath = '—';
  String _fileName = '—';

  @override
  void initState() {
    super.initState();
    _loadFileStats();
  }

  Future<void> _loadFileStats() async {
    try {
      final File? file = await widget.asset.file;
      if (!mounted) return;
      if (file == null) {
        setState(() {
          _fileSize = 'Desconocido';
          _fileName = widget.asset.title ?? 'Sin nombre';
        });
        return;
      }
      final bytes = await file.length();
      if (!mounted) return;
      setState(() {
        _fileSize = _formatBytes(bytes);
        _filePath = file.path;
        _fileName = widget.asset.title ?? file.uri.pathSegments.last;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fileSize = 'Desconocido';
        _fileName = widget.asset.title ?? 'Sin nombre';
      });
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${formatDayHeader(dt)} · $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final a = widget.asset;

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
            Row(
              children: [
                Icon(
                  CupertinoIcons.info_circle,
                  size: 19,
                  color: p.textPrimary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Información',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _InfoRow(label: 'Archivo', value: _fileName, palette: p),
            _InfoRow(
              label: 'Fecha',
              value: _formatTime(a.createDateTime),
              palette: p,
            ),
            _InfoRow(
              label: 'Resolución',
              value: '${a.width} × ${a.height} px',
              palette: p,
            ),
            _InfoRow(label: 'Peso', value: _fileSize, palette: p),
            if (a.type == AssetType.video)
              _InfoRow(
                label: 'Duración',
                value: formatVideoDuration(Duration(seconds: a.duration)),
                palette: p,
              ),
            _InfoRow(
              label: 'Formato',
              value: a.mimeType ?? '—',
              palette: p,
            ),
            _InfoRow(
              label: 'Ubicación',
              value: a.relativePath ?? _filePath,
              palette: p,
              isLast: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.palette,
    this.isLast = false,
  });

  final String label;
  final String value;
  final AppPalette palette;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : Border(
                bottom: BorderSide(color: palette.hairline, width: 0.5),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13.5,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
