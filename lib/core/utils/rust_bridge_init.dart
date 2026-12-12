import 'package:memories/src/rust/frb_generated.dart';

Future<void>? _rustInitFuture;

Future<void> ensureRustInitialized() {
  return _rustInitFuture ??= RustLib.init();
}
