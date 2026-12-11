import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:memories/app.dart';
import 'package:memories/src/rust/api/image_editor.dart';
import 'package:memories/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => await RustLib.init());

  testWidgets('Can initialize Rust engine and render app', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MemoriesApp());
    expect(find.text('Memories'), findsOneWidget);
    expect(engineVersion(), 'memories-engine 0.1.0');
  });
}
