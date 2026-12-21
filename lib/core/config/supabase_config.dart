/// Compile-time Supabase configuration.
///
/// Pass with:
///   flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
class SupabaseConfig {
  final String url;
  final String anonKey;

  const SupabaseConfig({required this.url, required this.anonKey});

  static const String _url = String.fromEnvironment('SUPABASE_URL');
  static const String _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  factory SupabaseConfig.fromEnvironment() =>
      const SupabaseConfig(url: _url, anonKey: _anonKey);

  bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;
}
