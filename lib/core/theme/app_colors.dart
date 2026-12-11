import 'package:material_ui/material_ui.dart';

class AppPalette {
  const AppPalette({
    required this.bg,
    required this.surface,
    required this.graphite,
    required this.hairline,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accentMuted,
  });

  final Color bg;
  final Color surface;
  final Color graphite;
  final Color hairline;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color accentMuted;

  static const dark = AppPalette(
    bg: Color(0xFF000000),
    surface: Color(0xFF121212),
    graphite: Color(0xFF1C1C1E),
    hairline: Color(0xFF2C2C2E),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFF8E8E93),
    accent: Color(0xFFFFFFFF),
    accentMuted: Color(0xFFE5E5EA),
  );

  static const light = AppPalette(
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFF2F2F7),
    graphite: Color(0xFFE5E5EA),
    hairline: Color(0xFFD1D1D6),
    textPrimary: Color(0xFF000000),
    textSecondary: Color(0xFF8E8E93),
    accent: Color(0xFF000000),
    accentMuted: Color(0xFF3A3A3C),
  );

  static AppPalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}
