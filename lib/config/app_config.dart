class AppConfig {
  /// Automatically injected by GitHub Actions during build via:
  /// --dart-define=GITHUB_REPO=owner/repo
  /// If you build locally, replace the defaultValue with your own GitHub repo.
  static const String githubRepo = String.fromEnvironment(
    'GITHUB_REPO',
    defaultValue: 'jahedhasanwww-cell/call-bubble-recorder',
  );

  static String get latestReleaseApiUrl =>
      'https://api.github.com/repos/$githubRepo/releases/latest';
}
