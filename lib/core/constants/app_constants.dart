abstract final class AppConstants {
  static const String appName = 'Memories';
  static const String repoOwner = 'gab8mar';
  static const String repoName = 'memories';
  static const String latestReleaseApi =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const String releasesUrl =
      'https://github.com/$repoOwner/$repoName/releases/latest';
  static const int imageCacheMaxBytes = 100 << 20; // 100 MB
  static const int imageCacheMaxCount = 300;
  static const String updaterChannel = 'com.gab8mar.memories/updater';
  static const String themeModePrefsKey = 'theme_mode';
}
