import 'package:shared_preferences/shared_preferences.dart';

/// Server address and public key. Built in with --dart-define, or typed once on the phone.
/// The publishable key is meant to be public; the service-role key must never appear here.
class AppConfig {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const tileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
  static const tileCredit = String.fromEnvironment('MAP_CREDIT', defaultValue: '© OpenStreetMap contributors');

  static String url = _url, key = _key;
  static bool get builtIn => _url.isNotEmpty && _key.isNotEmpty;
  static bool get ready => url.isNotEmpty && key.isNotEmpty;

  static Future<void> load() async {
    if (builtIn) return;
    final p = await SharedPreferences.getInstance();
    url = p.getString('server_url') ?? '';
    key = p.getString('server_key') ?? '';
  }

  static Future<void> save(String newUrl, String newKey) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('server_url', url = newUrl);
    await p.setString('server_key', key = newKey);
  }

  /// Null when fine, otherwise what is wrong.
  static String? problem(String u, String k) {
    final uri = Uri.tryParse(u);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return 'The address should look like https://abcd.supabase.co';
    if (k.length < 20) return 'That key is too short.';
    if (k.startsWith('sb_secret_')) return 'That is the secret key. Use the publishable (anon) key.';
    return null;
  }
}
