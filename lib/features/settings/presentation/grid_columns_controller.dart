import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';

class GridColumnsController extends Notifier<int> {
  static const String prefsKey = 'grid_columns';
  static const int defaultColumns = 3;

  @override
  int build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final stored = prefs.getInt(prefsKey);
    if (stored != null && stored >= 3 && stored <= 5) {
      return stored;
    }
    return defaultColumns;
  }

  Future<void> setColumns(int columns) async {
    final clamped = columns.clamp(3, 5);
    state = clamped;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setInt(prefsKey, clamped);
  }
}

final gridColumnsProvider = NotifierProvider<GridColumnsController, int>(
  GridColumnsController.new,
);
