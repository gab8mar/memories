import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/constants/app_constants.dart';
import 'package:memories/features/settings/domain/update_info.dart';
import 'package:memories/features/settings/domain/version_compare.dart';
import 'package:path_provider/path_provider.dart';

class UpdateCancelledException implements Exception {
  const UpdateCancelledException();
}

class UpdateCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }
}

class UpdateRepository {
  static const _channel = MethodChannel(AppConstants.updaterChannel);

  Future<bool> hasInternet() async {
    try {
      final result = await InternetAddress.lookup('api.github.com')
          .timeout(const Duration(seconds: 3));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<String> getDeviceAbi() async {
    try {
      final abi = await _channel.invokeMethod<String>('getAbi');
      return (abi == null || abi.isEmpty) ? 'arm64-v8a' : abi;
    } catch (_) {
      return 'arm64-v8a';
    }
  }

  Future<bool> canInstallPackages() async {
    final allowed = await _channel.invokeMethod<bool>('canInstall');
    return allowed ?? false;
  }

  Future<void> openInstallSettings() async {
    await _channel.invokeMethod<void>('openInstallSettings');
  }

  Future<void> installApk(String filePath) async {
    await _channel.invokeMethod<void>('installApk', {'path': filePath});
  }

  Future<UpdateInfo> checkLatest({
    required String currentVersion,
    required String deviceAbi,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(Uri.parse(AppConstants.latestReleaseApi))
          .timeout(const Duration(seconds: 10));
      request.headers.set('Accept', 'application/vnd.github+json');
      request.headers.set('User-Agent', 'Memories-Android');

      final response =
          await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'GitHub respondió HTTP ${response.statusCode}',
        );
      }

      final body = await response.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map<String, dynamic>;

      final tagName = (json['tag_name'] as String? ?? '').trim();
      if (tagName.isEmpty) {
        throw const FormatException('Release sin etiqueta válida');
      }

      final cleanLatest = cleanVersionTag(tagName);
      final notes = (json['body'] as String? ?? '').trim();
      final assets = (json['assets'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();

      String? fallbackUrl;
      var fallbackSize = 0;
      String? matchedUrl;
      var matchedSize = 0;
      final abiLower = deviceAbi.toLowerCase();

      for (final item in assets) {
        final name = (item['name'] as String? ?? '').trim();
        if (!name.toLowerCase().endsWith('.apk')) continue;
        final url = (item['browser_download_url'] as String? ?? '').trim();
        if (url.isEmpty) continue;
        final size = (item['size'] as num?)?.toInt() ?? 0;

        if (fallbackUrl == null) {
          fallbackUrl = url;
          fallbackSize = size;
        }
        if (name.toLowerCase().contains(abiLower)) {
          matchedUrl = url;
          matchedSize = size;
          break;
        }
      }

      return UpdateInfo(
        latestTag: tagName,
        latestVersion: cleanLatest,
        isUpdateAvailable: compareVersions(cleanLatest, currentVersion) > 0,
        releaseNotes: notes,
        apkUrl: matchedUrl ?? fallbackUrl,
        apkSizeBytes: matchedUrl != null ? matchedSize : fallbackSize,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<File> downloadApk({
    required String url,
    required void Function(double progress) onProgress,
    required UpdateCancelToken cancelToken,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final updatesDir = Directory('${tempDir.path}/updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final destFile = File('${updatesDir.path}/memories-update.apk');
    if (await destFile.exists()) {
      await destFile.delete();
    }

    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 15);

    try {
      var currentUri = Uri.parse(url);
      HttpClientResponse? activeResponse;

      for (var redirects = 0; redirects < 6; redirects++) {
        if (cancelToken.isCancelled) {
          throw const UpdateCancelledException();
        }
        final request = await client
            .getUrl(currentUri)
            .timeout(const Duration(seconds: 15));
        request.followRedirects = false;
        request.headers.set('User-Agent', 'Memories-Android');

        final response =
            await request.close().timeout(const Duration(seconds: 30));
        if (response.statusCode >= 300 && response.statusCode < 400) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          await response.drain<void>();
          if (location == null || location.isEmpty) {
            throw const HttpException('Redirección sin destino');
          }
          currentUri = currentUri.resolve(location);
          continue;
        }
        activeResponse = response;
        break;
      }

      if (activeResponse == null) {
        throw const HttpException('Demasiadas redirecciones al descargar');
      }
      if (activeResponse.statusCode < 200 || activeResponse.statusCode >= 300) {
        await activeResponse.drain<void>();
        throw HttpException(
          'Error al descargar APK (HTTP ${activeResponse.statusCode})',
        );
      }

      final totalBytes = activeResponse.contentLength;
      var downloaded = 0;
      final sink = destFile.openWrite();

      try {
        await for (final chunk in activeResponse) {
          if (cancelToken.isCancelled) {
            throw const UpdateCancelledException();
          }
          sink.add(chunk);
          downloaded += chunk.length;
          if (totalBytes > 0) {
            onProgress((downloaded / totalBytes).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (cancelToken.isCancelled) {
        if (await destFile.exists()) {
          await destFile.delete();
        }
        throw const UpdateCancelledException();
      }

      final length = await destFile.length();
      if (length <= 0) {
        throw const FileSystemException('El APK descargado está vacío');
      }

      onProgress(1.0);
      return destFile;
    } catch (e) {
      if (e is UpdateCancelledException && await destFile.exists()) {
        await destFile.delete();
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}

final updateRepositoryProvider = Provider<UpdateRepository>((ref) {
  return UpdateRepository();
});
