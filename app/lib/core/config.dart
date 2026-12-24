/// The HUNTED server. The app always knows it, so nobody has to type anything.
/// The publishable key is meant to be public; the secret or service-role key must never appear here.
class AppConfig {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Another server can be chosen with --dart-define, for example for development. Both values are needed.
  static const _other = _url != '' && _key != '';
  static const url = _other ? _url : 'https://eemwpapmxsrkdseaeweu.supabase.co';
  static const key = _other ? _key : 'sb_publishable__ICiMYzDqLHAwTl-b9QIlw_ButF3ULd';

  static const version = String.fromEnvironment('HUNTED_VERSION', defaultValue: 'dev');
  static const tileUrl = String.fromEnvironment('MAP_TILE_URL', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
  static const tileCredit = String.fromEnvironment('MAP_CREDIT', defaultValue: '© OpenStreetMap contributors');
}
