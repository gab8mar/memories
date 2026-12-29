import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/features/cloud_import/domain/import_state.dart';

class CloudImportRepository {
  static const MethodChannel _methodChannel = MethodChannel(
    'com.gab8mar.memories/importer',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.gab8mar.memories/importer_events',
  );

  Future<ImportSummary> pickFromGooglePhotos() async {
    final map = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'pickCloudMedia',
    );
    return ImportSummary.fromMap(map ?? const {});
  }

  Future<ImportSummary> pickTakeoutZips() async {
    final map = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'pickTakeoutZips',
    );
    return ImportSummary.fromMap(map ?? const {});
  }

  Future<bool> hasPendingSharedImport() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'hasPendingSharedImport',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<ImportSummary> consumePendingSharedImport() async {
    final map = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'consumePendingSharedImport',
    );
    return ImportSummary.fromMap(map ?? const {});
  }

  Future<void> cancelImport() async {
    try {
      await _methodChannel.invokeMethod<bool>('cancelImport');
    } on MissingPluginException {
      // Ignore in tests or unsupported platforms.
    }
  }

  Stream<Map<Object?, Object?>> eventStream() {
    return _eventChannel.receiveBroadcastStream().where(
      (event) => event is Map,
    ).cast<Map<Object?, Object?>>();
  }
}

final cloudImportRepositoryProvider = Provider<CloudImportRepository>((ref) {
  return CloudImportRepository();
});
