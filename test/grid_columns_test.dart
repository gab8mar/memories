import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';
import 'package:memories/features/settings/presentation/grid_columns_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('GridColumnsController defaults to 3 and persists changes', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(gridColumnsProvider), 3);

    await container.read(gridColumnsProvider.notifier).setColumns(4);
    expect(container.read(gridColumnsProvider), 4);
    expect(prefs.getInt(GridColumnsController.prefsKey), 4);
  });
}
