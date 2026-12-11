import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_theme.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';
import 'package:memories/features/albums/domain/album_summary.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/favorites/presentation/favorites_controller.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:memories/features/home/presentation/home_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGalleryController extends GalleryController {
  @override
  GalleryState build() => const GalleryState(isLoading: false, hasMore: false);
}

class _FakeAlbumsController extends AlbumsController {
  @override
  Future<List<AlbumSummary>> build() async => const [];
}

void main() {
  testWidgets('HomeShell renders Fotos, Álbumes and Favoritos tabs', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          galleryControllerProvider.overrideWith(_FakeGalleryController.new),
          albumsProvider.overrideWith(_FakeAlbumsController.new),
          favoriteIdsProvider.overrideWith(
            (ref) => Stream.value(const <String>{}),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const HomeShell(enableMediaChangeNotify: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fotos'), findsWidgets);
    expect(find.text('Sin fotos ni videos'), findsOneWidget);

    await tester.tap(find.text('Álbumes'));
    await tester.pumpAndSettle();
    expect(find.text('Sin álbumes disponibles'), findsOneWidget);

    await tester.tap(find.text('Favoritos'));
    await tester.pumpAndSettle();
    expect(find.text('Aún no tienes favoritos'), findsOneWidget);
  });
}
