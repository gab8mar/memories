import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/constants/app_constants.dart';
import 'package:memories/core/theme/app_appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden');
});

class AppAppearanceController extends Notifier<AppAppearanceState> {
  static const String _bgTypeKey = 'custom_bg_type';
  static const String _solidKey = 'custom_bg_solid';
  static const String _gradientKey = 'custom_bg_gradient';
  static const String _photoKey = 'custom_bg_photo';

  @override
  AppAppearanceState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final rawChoice = prefs.getString(AppConstants.themeModePrefsKey);
    final choice = switch (rawChoice) {
      'light' => AppThemeChoice.light,
      'custom' => AppThemeChoice.custom,
      _ => AppThemeChoice.dark,
    };

    final rawBgType = prefs.getString(_bgTypeKey);
    final bgType = switch (rawBgType) {
      'solid' => CustomBackgroundType.solid,
      'photo' => CustomBackgroundType.photo,
      _ => CustomBackgroundType.gradient,
    };

    final solid = prefs.getInt(_solidKey) ?? 0xFF0D1B2A;
    final gradient = prefs.getString(_gradientKey) ?? 'aurora';
    final photo = prefs.getString(_photoKey);

    return AppAppearanceState(
      choice: choice,
      backgroundType: bgType,
      solidColorValue: solid,
      gradientId: gradient,
      photoPath: photo,
    );
  }

  Future<void> setChoice(AppThemeChoice choice) async {
    state = state.copyWith(choice: choice);
    final prefs = ref.read(sharedPreferencesProvider);
    final raw = switch (choice) {
      AppThemeChoice.light => 'light',
      AppThemeChoice.custom => 'custom',
      AppThemeChoice.dark => 'dark',
    };
    await prefs.setString(AppConstants.themeModePrefsKey, raw);
  }

  Future<void> setBackgroundType(CustomBackgroundType type) async {
    state = state.copyWith(backgroundType: type);
    final prefs = ref.read(sharedPreferencesProvider);
    final raw = switch (type) {
      CustomBackgroundType.solid => 'solid',
      CustomBackgroundType.gradient => 'gradient',
      CustomBackgroundType.photo => 'photo',
    };
    await prefs.setString(_bgTypeKey, raw);
  }

  Future<void> setSolidColor(int colorValue) async {
    state = state.copyWith(
      choice: AppThemeChoice.custom,
      backgroundType: CustomBackgroundType.solid,
      solidColorValue: colorValue,
    );
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(AppConstants.themeModePrefsKey, 'custom');
    await prefs.setString(_bgTypeKey, 'solid');
    await prefs.setInt(_solidKey, colorValue);
  }

  Future<void> setGradient(String gradientId) async {
    state = state.copyWith(
      choice: AppThemeChoice.custom,
      backgroundType: CustomBackgroundType.gradient,
      gradientId: gradientId,
    );
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(AppConstants.themeModePrefsKey, 'custom');
    await prefs.setString(_bgTypeKey, 'gradient');
    await prefs.setString(_gradientKey, gradientId);
  }

  Future<void> setPhotoPath(String? path) async {
    state = state.copyWith(
      choice: AppThemeChoice.custom,
      backgroundType: CustomBackgroundType.photo,
      photoPath: path,
      clearPhotoPath: path == null,
    );
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(AppConstants.themeModePrefsKey, 'custom');
    await prefs.setString(_bgTypeKey, 'photo');
    if (path == null) {
      await prefs.remove(_photoKey);
    } else {
      await prefs.setString(_photoKey, path);
    }
  }
}

final appAppearanceProvider =
    NotifierProvider<AppAppearanceController, AppAppearanceState>(
  AppAppearanceController.new,
);
