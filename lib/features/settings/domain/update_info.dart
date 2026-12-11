class UpdateInfo {
  const UpdateInfo({
    required this.latestTag,
    required this.latestVersion,
    required this.isUpdateAvailable,
    required this.releaseNotes,
    required this.apkUrl,
    required this.apkSizeBytes,
  });

  final String latestTag;
  final String latestVersion;
  final bool isUpdateAvailable;
  final String releaseNotes;
  final String? apkUrl;
  final int apkSizeBytes;
}
