import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_theme.dart';
import 'package:memories/features/home/presentation/home_shell.dart';

void main() {
  testWidgets('HomeShell renders navigation tabs and switches pages', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const HomeShell(),
        ),
      ),
    );

    expect(find.text('Fotos'), findsWidgets);
    expect(find.text('Álbumes'), findsOneWidget);
    expect(find.text('Favoritos'), findsOneWidget);
    expect(find.text('Tus fotos aparecerán aquí'), findsOneWidget);

    await tester.tap(find.text('Álbumes'));
    await tester.pump();

    expect(find.text('Tus álbumes'), findsOneWidget);
  });
}
