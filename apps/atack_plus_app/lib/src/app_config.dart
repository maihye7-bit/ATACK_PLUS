enum AppConfigIssue { invalidUrl, missingKey }

class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabasePublishableKey,
  });

  factory AppConfig.fromEnvironment() => const AppConfig(
    supabaseUrl: String.fromEnvironment('SUPABASE_URL'),
    supabasePublishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  final String supabaseUrl;
  final String supabasePublishableKey;

  AppConfigIssue? get validationIssue {
    final uri = Uri.tryParse(supabaseUrl);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return AppConfigIssue.invalidUrl;
    }
    if (supabasePublishableKey.trim().isEmpty) {
      return AppConfigIssue.missingKey;
    }
    return null;
  }
}
