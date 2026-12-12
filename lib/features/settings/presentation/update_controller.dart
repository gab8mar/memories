import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:memories/core/utils/error_messages.dart';
import 'package:memories/features/settings/data/update_repository.dart';
import 'package:memories/features/settings/domain/update_info.dart';

enum UpdateStatus {
  idle,
  checking,
  offline,
  upToDate,
  available,
  downloading,
  readyToInstall,
  error,
}

class UpdateState {
  const UpdateState({
    this.status = UpdateStatus.idle,
    this.info,
    this.progress = 0.0,
    this.downloadedApkPath,
    this.errorMessage,
  });

  final UpdateStatus status;
  final UpdateInfo? info;
  final double progress;
  final String? downloadedApkPath;
  final String? errorMessage;

  UpdateState copyWith({
    UpdateStatus? status,
    UpdateInfo? info,
    double? progress,
    String? downloadedApkPath,
    String? errorMessage,
  }) {
    return UpdateState(
      status: status ?? this.status,
      info: info ?? this.info,
      progress: progress ?? this.progress,
      downloadedApkPath: downloadedApkPath ?? this.downloadedApkPath,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class UpdateController extends Notifier<UpdateState> {
  UpdateCancelToken? _cancelToken;

  @override
  UpdateState build() => const UpdateState();

  UpdateRepository get _repo => ref.read(updateRepositoryProvider);

  Future<void> checkForUpdate(String currentVersion) async {
    if (state.status == UpdateStatus.checking ||
        state.status == UpdateStatus.downloading) {
      return;
    }
    state = const UpdateState(status: UpdateStatus.checking);

    final online = await _repo.hasInternet();
    if (!online) {
      state = const UpdateState(status: UpdateStatus.offline);
      return;
    }

    try {
      final abi = await _repo.getDeviceAbi();
      final info = await _repo.checkLatest(
        currentVersion: currentVersion,
        deviceAbi: abi,
      );
      if (!info.isUpdateAvailable || info.apkUrl == null) {
        state = UpdateState(status: UpdateStatus.upToDate, info: info);
      } else {
        state = UpdateState(status: UpdateStatus.available, info: info);
      }
    } catch (e) {
      state = UpdateState(
        status: UpdateStatus.error,
        errorMessage: friendlyErrorMessage(
          e,
          fallback: 'No se pudo comprobar actualizaciones.',
        ),
      );
    }
  }

  Future<void> downloadUpdate() async {
    final info = state.info;
    final url = info?.apkUrl;
    if (info == null || url == null) return;

    final token = UpdateCancelToken();
    _cancelToken = token;
    state = UpdateState(
      status: UpdateStatus.downloading,
      info: info,
      progress: 0.0,
    );

    try {
      final file = await _repo.downloadApk(
        url: url,
        cancelToken: token,
        onProgress: (progress) {
          if (!token.isCancelled) {
            state = state.copyWith(
              status: UpdateStatus.downloading,
              progress: progress,
            );
          }
        },
      );
      state = UpdateState(
        status: UpdateStatus.readyToInstall,
        info: info,
        progress: 1.0,
        downloadedApkPath: file.path,
      );
    } on UpdateCancelledException {
      state = UpdateState(status: UpdateStatus.idle, info: info);
    } catch (e) {
      state = UpdateState(
        status: UpdateStatus.error,
        info: info,
        errorMessage: friendlyErrorMessage(
          e,
          fallback: 'Error al descargar la actualización.',
        ),
      );
    } finally {
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
      }
    }
  }

  void cancelDownload() {
    _cancelToken?.cancel();
  }

  Future<bool> canInstallPackages() => _repo.canInstallPackages();

  Future<void> openInstallSettings() => _repo.openInstallSettings();

  Future<void> installDownloadedApk() async {
    final path = state.downloadedApkPath;
    if (path == null) return;
    try {
      await _repo.installApk(path);
    } catch (e) {
      state = state.copyWith(
        status: UpdateStatus.error,
        errorMessage: friendlyErrorMessage(
          e,
          fallback: 'No se pudo abrir el instalador.',
        ),
      );
    }
  }

  void resetToIdle() {
    state = const UpdateState();
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
