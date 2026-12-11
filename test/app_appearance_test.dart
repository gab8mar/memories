import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_appearance.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('AppAppearanceController defaults to dark and persists custom themes',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(appAppearanceProvider).choice, AppThemeChoice.dark);
    expect(container.read(appAppearanceProvider).isDark, isTrue);

    await container
        .read(appAppearanceProvider.notifier)
        .setChoice(AppThemeChoice.light);
    expect(container.read(appAppearanceProvider).themeMode, ThemeMode.light);

    await container
        .read(appAppearanceProvider.notifier)
        .setSolidColor(0xFFEFE8DC); // light sand
    var state = container.read(appAppearanceProvider);
    expect(state.choice, AppThemeChoice.custom);
    expect(state.backgroundType, CustomBackgroundType.solid);
    expect(state.isDark, isFalse);

    await container
        .read(appAppearanceProvider.notifier)
        .setSolidColor(0xFF0D1B2A); // midnight dark
    expect(container.read(appAppearanceProvider).isDark, isTrue);

    await container
        .read(appAppearanceProvider.notifier)
        .setGradient('soft_dawn');
    state = container.read(appAppearanceProvider);
    expect(state.backgroundType, CustomBackgroundType.gradient);
    expect(state.isDark, isFalse);

    await container
        .read(appAppearanceProvider.notifier)
        .setPhotoPath('/tmp/custom_bg.jpg');
    state = container.read(appAppearanceProvider);
    expect(state.backgroundType, CustomBackgroundType.photo);
    expect(state.isDark, isTrue);
    expect(prefs.getString('custom_bg_photo'), '/tmp/custom_bg.jpg');
  });
}
