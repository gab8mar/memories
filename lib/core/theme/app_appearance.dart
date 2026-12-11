import 'package:material_ui/material_ui.dart';

enum AppThemeChoice { dark, light, custom }

enum CustomBackgroundType { solid, gradient, photo }

class GradientPreset {
  const GradientPreset({
    required this.id,
    required this.name,
    required this.colors,
    required this.isDark,
  });

  final String id;
  final String name;
  final List<Color> colors;
  final bool isDark;
}

const List<Color> kSolidBackgroundPresets = [
  Color(0xFF0A0A0C), // Obsidiana
  Color(0xFF0D1B2A), // Medianoche
  Color(0xFF0F241D), // Bosque
  Color(0xFF2A111A), // Vino
  Color(0xFF1F2128), // Grafito
  Color(0xFFEFE8DC), // Arena
  Color(0xFFE6EEF5), // Niebla
  Color(0xFFEEE9F6), // Lavanda
];

const List<GradientPreset> kGradientBackgroundPresets = [
  GradientPreset(
    id: 'aurora',
    name: 'Aurora',
    colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
    isDark: true,
  ),
  GradientPreset(
    id: 'indigo_night',
    name: 'Noche Índigo',
    colors: [Color(0xFF090D16), Color(0xFF1A1F38), Color(0xFF2A265F)],
    isDark: true,
  ),
  GradientPreset(
    id: 'sunset',
    name: 'Atardecer',
    colors: [Color(0xFF231123), Color(0xFF531B36), Color(0xFF822D39)],
    isDark: true,
  ),
  GradientPreset(
    id: 'emerald',
    name: 'Esmeralda',
    colors: [Color(0xFF071B16), Color(0xFF0F3B2E), Color(0xFF1B5947)],
    isDark: true,
  ),
  GradientPreset(
    id: 'obsidian_gold',
    name: 'Obsidiana Oro',
    colors: [Color(0xFF0C0C0E), Color(0xFF1F1B16), Color(0xFF3A3122)],
    isDark: true,
  ),
  GradientPreset(
    id: 'ocean',
    name: 'Océano',
    colors: [Color(0xFF081C2E), Color(0xFF123B58), Color(0xFF1E5F7A)],
    isDark: true,
  ),
  GradientPreset(
    id: 'soft_dawn',
    name: 'Amanecer suave',
    colors: [Color(0xFFF6ECE8), Color(0xFFEADCF0), Color(0xFFDDE8F6)],
    isDark: false,
  ),
  GradientPreset(
    id: 'arctic_breeze',
    name: 'Brisa ártica',
    colors: [Color(0xFFEBF3F7), Color(0xFFD9E6F2), Color(0xFFCEDCEB)],
    isDark: false,
  ),
];

class AppAppearanceState {
  const AppAppearanceState({
    this.choice = AppThemeChoice.dark,
    this.backgroundType = CustomBackgroundType.gradient,
    this.solidColorValue = 0xFF0D1B2A,
    this.gradientId = 'aurora',
    this.photoPath,
  });

  final AppThemeChoice choice;
  final CustomBackgroundType backgroundType;
  final int solidColorValue;
  final String gradientId;
  final String? photoPath;

  GradientPreset get selectedGradient {
    return kGradientBackgroundPresets.firstWhere(
      (g) => g.id == gradientId,
      orElse: () => kGradientBackgroundPresets.first,
    );
  }

  bool get isDark {
    switch (choice) {
      case AppThemeChoice.dark:
        return true;
      case AppThemeChoice.light:
        return false;
      case AppThemeChoice.custom:
        switch (backgroundType) {
          case CustomBackgroundType.solid:
            return Color(solidColorValue).computeLuminance() < 0.42;
          case CustomBackgroundType.gradient:
            return selectedGradient.isDark;
          case CustomBackgroundType.photo:
            return true;
        }
    }
  }

  ThemeMode get themeMode => isDark ? ThemeMode.dark : ThemeMode.light;

  AppAppearanceState copyWith({
    AppThemeChoice? choice,
    CustomBackgroundType? backgroundType,
    int? solidColorValue,
    String? gradientId,
    String? photoPath,
    bool clearPhotoPath = false,
  }) {
    return AppAppearanceState(
      choice: choice ?? this.choice,
      backgroundType: backgroundType ?? this.backgroundType,
      solidColorValue: solidColorValue ?? this.solidColorValue,
      gradientId: gradientId ?? this.gradientId,
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
    );
  }
}
