import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memories/core/theme/app_theme.dart';
import 'package:memories/core/theme/theme_mode_controller.dart';
import 'package:memories/features/albums/domain/album_summary.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/cloud_import/data/cloud_import_repository.dart';
import 'package:memories/features/cloud_import/domain/import_state.dart';
import 'package:memories/features/cloud_import/presentation/cloud_import_controller.dart';
import 'package:memories/features/cloud_import/presentation/google_photos_import_page.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCloudImportRepository extends CloudImportRepository {
  _FakeCloudImportRepository();

  final StreamController<Map<Object?, Object?>> events =
      StreamController<Map<Object?, Object?>>.broadcast();

  ImportSummary? pickerResult;
  ImportSummary? takeoutResult;
  ImportSummary? sharedResult;
  bool pendingShared = false;
  Object? throwOnPick;
  int cancelCalls = 0;
  Completer<ImportSummary>? takeoutCompleter;

  @override
  Stream<Map<Object?, Object?>> eventStream() => events.stream;

  @override
  Future<ImportSummary> pickFromGooglePhotos() async {
    if (throwOnPick != null) throw throwOnPick!;
    return pickerResult ??
        const ImportSummary(
          imported: 0,
          skipped: 0,
          failed: 0,
          total: 0,
          cancelled: true,
          empty: false,
        );
  }

  @override
  Future<ImportSummary> pickTakeoutZips() async {
    if (takeoutCompleter != null) return takeoutCompleter!.future;
    return takeoutResult ??
        const ImportSummary(
          imported: 0,
          skipped: 0,
          failed: 0,
          total: 0,
          cancelled: true,
          empty: false,
        );
  }

  @override
  Future<bool> hasPendingSharedImport() async => pendingShared;

  @override
  Future<ImportSummary> consumePendingSharedImport() async {
    pendingShared = false;
    return sharedResult ??
        const ImportSummary(
          imported: 0,
          skipped: 0,
          failed: 0,
          total: 0,
          cancelled: false,
          empty: true,
        );
  }

  @override
  Future<void> cancelImport() async {
    cancelCalls++;
  }

  void dispose() {
    events.close();
  }
}

class _CountingGalleryController extends GalleryController {
  int refreshCalls = 0;

  @override
  GalleryState build() => const GalleryState(isLoading: false, hasMore: false);

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }
}

class _CountingAlbumsController extends AlbumsController {
  int refreshCalls = 0;

  @override
  Future<List<AlbumSummary>> build() async => const [];

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }
}

void main() {
  group('Import domain models', () {
    test('ImportSummary.fromMap parses values and defaults safely', () {
      final full = ImportSummary.fromMap({
        'imported': 12,
        'skipped': 3,
        'failed': 1,
        'total': 16,
        'cancelled': false,
        'empty': false,
      });
      expect(full.imported, 12);
      expect(full.skipped, 3);
      expect(full.failed, 1);
      expect(full.total, 16);
      expect(full.cancelled, isFalse);
      expect(full.empty, isFalse);

      final empty = ImportSummary.fromMap(const {});
      expect(empty.imported, 0);
      expect(empty.skipped, 0);
      expect(empty.failed, 0);
      expect(empty.total, 0);
      expect(empty.cancelled, isFalse);
      expect(empty.empty, isFalse);
    });

    test('ImportProgressEvent.fromMap parses progress payload', () {
      final event = ImportProgressEvent.fromMap({
        'source': 'takeout',
        'processed': 5,
        'total': 10,
        'imported': 4,
        'skipped': 1,
        'failed': 0,
        'currentName': 'IMG_20250101.jpg',
      });
      expect(event.source, ImportSource.takeout);
      expect(event.processed, 5);
      expect(event.total, 10);
      expect(event.imported, 4);
      expect(event.skipped, 1);
      expect(event.failed, 0);
      expect(event.currentName, 'IMG_20250101.jpg');
    });

    test('CloudImportState.progress handles zero and positive totals', () {
      expect(const CloudImportState(total: 0).progress, isNull);
      expect(
        const CloudImportState(processed: 3, total: 6).progress,
        closeTo(0.5, 0.0001),
      );
      expect(
        const CloudImportState(processed: 10, total: 6).progress,
        1.0,
      );
    });
  });

  group('CloudImportController', () {
    late _FakeCloudImportRepository repo;
    late _CountingGalleryController gallery;
    late _CountingAlbumsController albums;
    late ProviderContainer container;

    setUp(() {
      repo = _FakeCloudImportRepository();
      gallery = _CountingGalleryController();
      albums = _CountingAlbumsController();
      container = ProviderContainer(
        overrides: [
          cloudImportRepositoryProvider.overrideWithValue(repo),
          galleryControllerProvider.overrideWith(() => gallery),
          albumsProvider.overrideWith(() => albums),
        ],
      );
    });

    tearDown(() {
      container.dispose();
      repo.dispose();
    });

    test('picker import refreshes gallery and albums when items imported', () async {
      repo.pickerResult = const ImportSummary(
        imported: 3,
        skipped: 1,
        failed: 0,
        total: 4,
        cancelled: false,
        empty: false,
      );

      final notifier = container.read(cloudImportControllerProvider.notifier);
      await notifier.importFromGooglePhotos();

      final state = container.read(cloudImportControllerProvider);
      expect(state.status, ImportStatus.completed);
      expect(state.source, ImportSource.picker);
      expect(state.imported, 3);
      expect(state.skipped, 1);
      expect(gallery.refreshCalls, 1);
      expect(albums.refreshCalls, 1);
    });

    test('picker cancel returns directly to idle without refreshing', () async {
      repo.pickerResult = const ImportSummary(
        imported: 0,
        skipped: 0,
        failed: 0,
        total: 0,
        cancelled: true,
        empty: false,
      );

      final notifier = container.read(cloudImportControllerProvider.notifier);
      await notifier.importFromGooglePhotos();

      final state = container.read(cloudImportControllerProvider);
      expect(state.status, ImportStatus.idle);
      expect(gallery.refreshCalls, 0);
      expect(albums.refreshCalls, 0);
    });

    test('takeout import updates progress from native events', () async {
      repo.takeoutCompleter = Completer<ImportSummary>();
      final notifier = container.read(cloudImportControllerProvider.notifier);
      final future = notifier.importFromTakeoutZips();

      expect(
        container.read(cloudImportControllerProvider).status,
        ImportStatus.picking,
      );

      repo.events.add({
        'type': 'progress',
        'source': 'takeout',
        'processed': 2,
        'total': 5,
        'imported': 2,
        'skipped': 0,
        'failed': 0,
        'currentName': 'viaje.jpg',
      });
      await Future<void>.delayed(Duration.zero);

      final during = container.read(cloudImportControllerProvider);
      expect(during.status, ImportStatus.importing);
      expect(during.source, ImportSource.takeout);
      expect(during.processed, 2);
      expect(during.total, 5);
      expect(during.currentName, 'viaje.jpg');

      repo.takeoutCompleter!.complete(
        const ImportSummary(
          imported: 5,
          skipped: 0,
          failed: 0,
          total: 5,
          cancelled: false,
          empty: false,
        ),
      );
      await future;

      final after = container.read(cloudImportControllerProvider);
      expect(after.status, ImportStatus.completed);
      expect(after.imported, 5);
      expect(gallery.refreshCalls, 1);
      expect(albums.refreshCalls, 1);
    });

    test('shared_received event triggers pending shared import', () async {
      repo.sharedResult = const ImportSummary(
        imported: 2,
        skipped: 0,
        failed: 0,
        total: 2,
        cancelled: false,
        empty: false,
      );

      container.read(cloudImportControllerProvider);
      repo.events.add({'type': 'shared_received', 'count': 2});
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final state = container.read(cloudImportControllerProvider);
      expect(state.status, ImportStatus.completed);
      expect(state.source, ImportSource.share);
      expect(state.imported, 2);
      expect(gallery.refreshCalls, 1);
    });

    test('errors transition state to ImportStatus.error', () async {
      repo.throwOnPick = Exception('boom');
      await container
          .read(cloudImportControllerProvider.notifier)
          .importFromGooglePhotos();

      final state = container.read(cloudImportControllerProvider);
      expect(state.status, ImportStatus.error);
      expect(state.errorMessage, isNotNull);
    });
  });

  testWidgets('GooglePhotosImportPage renders both actions and share tip', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeCloudImportRepository();
    addTearDown(repo.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          cloudImportRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const GooglePhotosImportPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Importar de Google Fotos'), findsOneWidget);
    expect(find.text('Elegir desde Google Fotos'), findsOneWidget);
    expect(
      find.text('Importar respaldo de Google Takeout (.zip)'),
      findsOneWidget,
    );
    expect(find.textContaining('Compartir'), findsOneWidget);
    expect(find.textContaining('takeout.google.com'), findsOneWidget);
  });
}
