import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/features/albums/presentation/albums_controller.dart';
import 'package:memories/features/cloud_import/data/cloud_import_repository.dart';
import 'package:memories/features/cloud_import/domain/import_state.dart';
import 'package:memories/features/gallery/presentation/gallery_controller.dart';

class CloudImportController extends Notifier<CloudImportState> {
  StreamSubscription<Map<Object?, Object?>>? _eventSub;

  CloudImportRepository get _repo => ref.read(cloudImportRepositoryProvider);

  @override
  CloudImportState build() {
    _listenEvents();
    ref.onDispose(() {
      _eventSub?.cancel();
      _eventSub = null;
    });
    return const CloudImportState();
  }

  void _listenEvents() {
    try {
      _eventSub = _repo.eventStream().listen(
        _handleNativeEvent,
        onError: (_) {
          // Ignore missing platform channel errors in widget tests/desktop.
        },
      );
    } on MissingPluginException {
      // Ignore in unsupported environments.
    } catch (_) {
      // Ignore stream setup failures.
    }
  }

  void _handleNativeEvent(Map<Object?, Object?> event) {
    final type = event['type'] as String?;
    if (type == 'progress') {
      final p = ImportProgressEvent.fromMap(event);
      state = state.copyWith(
        status: ImportStatus.importing,
        source: p.source,
        processed: p.processed,
        total: p.total,
        imported: p.imported,
        skipped: p.skipped,
        failed: p.failed,
        currentName: p.currentName,
        clearError: true,
      );
    } else if (type == 'shared_received') {
      if (state.status == ImportStatus.idle ||
          state.status == ImportStatus.completed ||
          state.status == ImportStatus.error) {
        unawaited(importPendingShared());
      }
    }
  }

  Future<void> checkPendingSharedImport() async {
    if (state.status == ImportStatus.picking ||
        state.status == ImportStatus.importing) {
      return;
    }
    try {
      final hasPending = await _repo.hasPendingSharedImport();
      if (hasPending) {
        await importPendingShared();
      }
    } on MissingPluginException {
      // Ignore in tests or unsupported platforms.
    } catch (_) {
      // Non-fatal check on startup.
    }
  }

  Future<void> importFromGooglePhotos() {
    return _runImport(
      source: ImportSource.picker,
      action: _repo.pickFromGooglePhotos,
      fallbackError: 'No se pudieron importar las fotos de Google Fotos.',
      ignoreEmpty: false,
    );
  }

  Future<void> importFromTakeoutZips() {
    return _runImport(
      source: ImportSource.takeout,
      action: _repo.pickTakeoutZips,
      fallbackError: 'No se pudo restaurar el respaldo de Google Takeout.',
      ignoreEmpty: false,
    );
  }

  Future<void> importPendingShared() {
    return _runImport(
      source: ImportSource.share,
      action: _repo.consumePendingSharedImport,
      fallbackError: 'No se pudieron guardar los archivos compartidos.',
      ignoreEmpty: true,
    );
  }

  Future<void> _runImport({
    required ImportSource source,
    required Future<ImportSummary> Function() action,
    required String fallbackError,
    required bool ignoreEmpty,
  }) async {
    if (state.status == ImportStatus.picking ||
        state.status == ImportStatus.importing) {
      return;
    }

    state = CloudImportState(
      status: ImportStatus.picking,
      source: source,
    );

    try {
      final summary = await action();

      if (summary.empty && ignoreEmpty) {
        state = const CloudImportState();
        return;
      }

      if (summary.cancelled &&
          summary.imported == 0 &&
          summary.skipped == 0 &&
          summary.failed == 0) {
        state = const CloudImportState();
        return;
      }

      if (summary.imported > 0) {
        ref.read(galleryControllerProvider.notifier).refresh();
        ref.read(albumsProvider.notifier).refresh();
      }

      state = CloudImportState(
        status: ImportStatus.completed,
        source: source,
        processed: summary.total,
        total: summary.total,
        imported: summary.imported,
        skipped: summary.skipped,
        failed: summary.failed,
        cancelled: summary.cancelled,
        empty: summary.empty,
      );
    } catch (e) {
      state = CloudImportState(
        status: ImportStatus.error,
        source: source,
        errorMessage: friendlyErrorMessage(e, fallback: fallbackError),
      );
    }
  }

  Future<void> cancelImport() async {
    await _repo.cancelImport();
  }

  void resetToIdle() {
    state = const CloudImportState();
  }
}

final cloudImportControllerProvider =
    NotifierProvider<CloudImportController, CloudImportState>(
      CloudImportController.new,
    );
