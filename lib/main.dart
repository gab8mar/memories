import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/app.dart';
import 'package:memories/core/constants/app_constants.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';
import 'package:memories/src/rust/frb_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = AppConstants.imageCacheMaxBytes
    ..maximumSize = AppConstants.imageCacheMaxCount;

  final results = await Future.wait<Object?>([
    RustLib.init(),
    SharedPreferences.getInstance(),
  ]);
  final prefs = results[1]! as SharedPreferences;

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const MemoriesApp(),
    ),
  );
}
