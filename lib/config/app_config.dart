class AppConfig {
  static const String githubRepo = String.fromEnvironment(
    'GITHUB_REPO',
    defaultValue: 'jahedhasanwww-cell/CallBubbleRecorder',
  );

  static String get latestReleaseApiUrl =>
      'https://api.github.com/repos/$githubRepo/releases/latest';
}
