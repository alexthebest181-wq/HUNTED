import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

typedef Json = Map<String, dynamic>;

class GameError implements Exception {
  GameError(this.code);
  final String code;
  @override
  String toString() => _text[code] ?? 'Something went wrong. Please try again.';

  static const _text = {
    'OFFLINE': 'No connection to the server.', 'NOT_SIGNED_IN': 'Please sign in again.', 'TOO_FAST': 'Slow down a little.',
    'USERNAME_TAKEN': 'That username is taken.', 'BAD_USERNAME': 'Use 3 to 16 letters, numbers or underscores.',
    'BAD_CODE': 'No party has that code.', 'PARTY_FULL': 'That party is full.', 'ALREADY_IN_PARTY': 'Leave your current party first.',
    'REMOVED_FROM_PARTY': 'The host removed you from that party.', 'MATCH_RUNNING': 'A match is already running.', 'NO_PARTY': 'You are not in a party.',
    'HOST_ONLY': 'Only the host can do that.', 'NEED_4_PLAYERS': 'You need at least 4 players.', 'NOT_READY': 'Everyone must be ready.',
    'SAFETY_NOT_ACCEPTED': 'Everyone must accept the safety rules first.', 'NO_AREA': 'Choose the playing area first.',
    'NEED_SAFE_POINTS': 'Not enough safe spots. Add more or enlarge the area.', 'BAD_AREA': 'That is outside the allowed area.',
    'TOO_CLOSE': 'Too close to another spot.', 'TOO_MANY_POINTS': 'That is enough spots.',
    'MAP_DATA_UNAVAILABLE': 'Map data is unavailable. Add safe spots yourself or try again.',
    'NO_MATCH': 'That match no longer exists.', 'MATCH_ENDED': 'The match is over.', 'NOT_ALIVE': 'You are out of this match.',
    'WRONG_PHASE': 'Not in this phase.', 'WRONG_TEAM': 'Your team cannot do that.', 'OUTSIDE_AREA': 'Return to the playing area first.',
    'TOO_FAR': 'Get within 5 metres.', 'ALREADY_DONE': 'Already completed.', 'SABOTAGED': 'This objective is sabotaged.',
    'NO_SESSION': 'Start the objective again.', 'COOLDOWN': 'Not ready yet.', 'NOTHING_TO_SABOTAGE': 'Nothing can be sabotaged right now.',
    'WEAK_GPS': 'GPS is too weak here.', 'NOT_ENOUGH_COINS': 'Not enough coins.', 'NOT_AT_SHOP': 'Walk to the shop on the map to buy.', 'ALREADY_BOUGHT': 'One per match.',
    'NOT_OWNED': 'You do not have that.', 'ALREADY_USED': 'Already used.', 'PICK_OBJECTIVE': 'Pick an objective first.',
    'NOT_DISRUPTED': 'The radio is not disrupted.', 'NOT_SABOTAGED': 'That objective is not sabotaged.',
    'AUTOMATIC': 'This works by itself when you are tagged.', 'NO_FREE_SPOT': 'No free safe spot left.', 'BAD_MESSAGE': 'Write 1 to 80 characters.',
    'NO_ABILITY': 'Your role has no active ability.', 'NOTHING_LEFT': 'No objectives left.', 'TOO_MANY_PHOTOS': 'Five photos is the limit.',
    'ALREADY_OWNED': 'You already own that.', 'IN_MATCH': 'Finish your match first.', 'NO_ONE_CLOSE': 'No Survivor within reach.',
    'BLOCKED': 'Last Chance blocked your tag.', 'RADIO_NOT_CONFIGURED': 'Radio is not set up on this server.', 'NO_RADIO': 'No radio access.',
    'ROUTE_UNAVAILABLE': 'No route found right now.',
  };
}

class Api {
  static SupabaseClient get db => Supabase.instance.client;
  static final _code = RegExp(r'[A-Z][A-Z0-9_]{4,}');

  static Future<T> _guard<T>(Future<T> Function() f, [int seconds = 25]) async {
    try {
      return await f().timeout(Duration(seconds: seconds));
    } on GameError {
      rethrow;
    } on PostgrestException catch (e) {
      throw GameError(_code.firstMatch(e.message)?.group(0) ?? 'UNKNOWN');
    } on FunctionException catch (e) {
      final d = e.details;
      throw GameError(d is Map && d['error'] is String ? d['error'] as String : 'UNKNOWN');
    } on TimeoutException {
      throw GameError('OFFLINE');
    } on SocketException {
      throw GameError('OFFLINE');
    } catch (e) {
      throw GameError('$e'.contains('SocketException') || '$e'.contains('ClientException') ? 'OFFLINE' : 'UNKNOWN');
    }
  }

  static Future<dynamic> call(String fn, [Json args = const {}, int seconds = 25]) => _guard(() async => await db.rpc(fn, params: args), seconds);
  static Future<Json> map(String fn, [Json args = const {}, int seconds = 25]) async => Map<String, dynamic>.from(await call(fn, args, seconds) as Map);
  static Future<Json> function(String name, [Json body = const {}]) => _guard(() async {
        final r = await db.functions.invoke(name, body: body);
        return Map<String, dynamic>.from(r.data as Map);
      });

  /// Fills the area with candidate spots. The free public map server only answers phones, so when the
  /// game server asks, this downloads the walking paths and hands them over. The server picks the spots.
  static Future<void> findSpots() async {
    final ask = (await function('safe-points'))['ask'];
    if (ask is! Map) return;
    final List<dynamic> ways;
    try {
      final r = await http.post(Uri.parse('${ask['server']}'), headers: {'User-Agent': 'HUNTED-game/1.0'}, body: {'data': '${ask['query']}'}).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw GameError('MAP_DATA_UNAVAILABLE');
      ways = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['elements'] as List;
    } catch (_) {
      throw GameError('MAP_DATA_UNAVAILABLE');
    }
    await function('safe-points', {'ways': ways.take(4000).toList()});
  }

  static Future<void> upload(String bucket, String path, Uint8List bytes) => _guard(() async {
        await db.storage.from(bucket).uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg'));
      });
  static Future<Uint8List> photo(String path) => _guard(() => db.storage.from('match-photos').download(path));
  static String? avatar(String? path) => path == null ? null : db.storage.from('avatars').getPublicUrl(path);

  /// Fires whenever the server says this match or party changed.
  static RealtimeChannel watch(String table, String column, String id, void Function() onChange) => db
      .channel('$table:$id')
      .onPostgresChanges(
          event: PostgresChangeEvent.all, schema: 'public', table: table,
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: column, value: id),
          callback: (_) => onChange())
      .subscribe();
}
