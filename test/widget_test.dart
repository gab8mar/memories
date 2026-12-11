import 'package:flutter_test/flutter_test.dart';
import 'package:memories/app.dart';

void main() {
  testWidgets('MemoriesApp renders Memories title', (WidgetTester tester) async {
    await tester.pumpWidget(const MemoriesApp());
    expect(find.text('Memories'), findsOneWidget);
  });
}
