import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_appearance.dart';
import 'package:memories/core/theme/app_colors.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';

class AppBackground extends ConsumerWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    final appearance = ref.watch(appAppearanceProvider);

    if (appearance.choice != AppThemeChoice.custom) {
      return ColoredBox(color: p.bg, child: child);
    }

    switch (appearance.backgroundType) {
      case CustomBackgroundType.solid:
        return ColoredBox(
          color: Color(appearance.solidColorValue),
          child: child,
        );
      case CustomBackgroundType.gradient:
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: appearance.selectedGradient.colors,
            ),
          ),
          child: child,
        );
      case CustomBackgroundType.photo:
        final path = appearance.photoPath;
        if (path == null || !File(path).existsSync()) {
          return ColoredBox(color: p.bg, child: child);
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              File(path),
              fit: BoxFit.cover,
              cacheWidth: 1080,
              errorBuilder: (_, _, _) => ColoredBox(color: p.bg),
            ),
            const ColoredBox(color: Color(0x73000000)),
            child,
          ],
        );
    }
  }
}
