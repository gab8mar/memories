import 'package:material_ui/material_ui.dart';
import 'package:memories/app.dart';
import 'package:memories/src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const MemoriesApp());
}
