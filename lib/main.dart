import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/app.dart';
import 'package:memories/core/constants/app_constants.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: ".env");
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = AppConstants.imageCacheMaxBytes
    ..maximumSize = AppConstants.imageCacheMaxCount;

  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const MemoriesApp(),
    ),
  );
}
