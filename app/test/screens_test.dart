// Drives the real screens with answers captured from the real database rules (supabase/tests/fixtures.sql).
// With --dart-define=SHOTS=<folder> it also saves a picture of each screen.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hunted/core/lang.dart' show Lang, languageCode;
import 'package:hunted/core/settings.dart';
import 'package:hunted/core/theme.dart' hide cut;
import 'package:hunted/map/game_map.dart';
import 'package:hunted/screens/auth.dart';
import 'package:hunted/screens/lobby.dart';
import 'package:hunted/screens/match.dart';
import 'package:hunted/screens/results.dart';
import 'package:hunted/screens/shell.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const shots = String.fromEnvironment('SHOTS');
final fx = jsonDecode(File('test/fixtures.json').readAsStringSync()) as Map<String, dynamic>;
final calls = <(String, Map<String, dynamic>)>[];
final answers = <String, Object?>{};
final cut = <String>{}; // Requests that never reach the server.

/// Moves the captured times so the match appears to be happening now.
Map<String, dynamic> live(String k) {
  final s = jsonDecode(jsonEncode(fx[k])) as Map<String, dynamic>;
  final by = DateTime.now().toUtc().difference(DateTime.parse(s['now'] as String));
  Object? fix(Object? v) => switch (v) {
        Map m => {for (final e in m.entries) '${e.key}': fix(e.value)},
        List l => [for (final x in l) fix(x)],
        String t when RegExp(r'^\d{4}-\d\d-\d\dT').hasMatch(t) => DateTime.parse(t).add(by).toIso8601String(),
        _ => v,
      };
  return fix(s)! as Map<String, dynamic>;
}

/// The same Survivor after walking to the shop.
Map<String, dynamic> atShop(Map<String, dynamic> s) => {
      ...s,
      'shop_at': {'lat': s['lat'], 'lng': s['lng'], 'in_range': true},
      'objectives': [for (final o in s['objectives'] as List) {...o as Map, 'in_range': false}],
    };

final client = MockClient((r) async {
  final name = r.url.pathSegments.last;
  final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
  calls.add((name, body));
  if (cut.contains(name)) throw const SocketException('no signal');
  final a = answers[name];
  if (a is Map && a['refuse'] != null) return http.Response(jsonEncode({'message': a['refuse'], 'code': 'P0001'}), 400, headers: {'content-type': 'application/json; charset=utf-8'}, request: r);
  return http.Response(jsonEncode(a), name == 'radio' ? 503 : 200, headers: {'content-type': 'application/json; charset=utf-8'}, request: r);
});

Future<void> shoot(WidgetTester t, String name) async {
  if (shots.isEmpty) return;
  final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('shot')));
  await t.runAsync(() async {
    final png = await (await b.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
    File('$shots/$name.png')..createSync(recursive: true)..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> open(WidgetTester t, Widget w, {Size size = const Size(390, 844), double scale = 1}) async {
  debugDisableShadows = shots.isEmpty; // Tests draw shadows as solid blocks; pictures need the real ones.
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: MaterialApp(debugShowCheckedModeBanner: false, theme: huntedTheme(),
      builder: (c, x) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: Lang(code: languageCode, child: x!)), home: w)));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

Future<void> close(WidgetTester t) async {
  debugDisableShadows = true;
  await t.pumpWidget(const SizedBox());
  await t.runAsync(() async {
    await Supabase.instance.client.removeAllChannels().timeout(const Duration(seconds: 1), onTimeout: () => []);
    await Supabase.instance.client.realtime.disconnect();
  });
  await t.pump(const Duration(seconds: 60));
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'vibration': false, 'effects': 0.0});
    await Settings.instance.load();
    // Plugins have no phone behind them here; answer "nothing" so the screens must cope.
    for (final c in ['flutter.baseflow.com/geolocator', 'flutter.baseflow.com/geolocator_android', 'dev.fluttercommunity.plus/battery', 'flutter.baseflow.com/permissions/methods', 'plugins.flutter.io/path_provider']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (m) async => switch (m.method) { 'isLocationServiceEnabled' => true, 'checkPermission' || 'requestPermission' => 0, 'getBatteryLevel' => 80, 'getApplicationCacheDirectory' || 'getTemporaryDirectory' => Directory.systemTemp.path, _ => null });
    }
    await Supabase.initialize(url: 'https://test.supabase.co', publishableKey: 'sb_publishable_test_0123456789', httpClient: client,
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), autoRefreshToken: false, detectSessionInUri: false));
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root != null) {
      final dir = '$root/bin/cache/artifacts/material_fonts';
      for (final (fam, files) in const [('Roboto', ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold', 'Roboto-Black']), ('MaterialIcons', ['MaterialIcons-Regular'])]) {
        final l = FontLoader(fam);
        for (final f in files) {
          final file = [File('$dir/$f.ttf'), File('$dir/$f.otf')].where((x) => x.existsSync()).firstOrNull;
          if (file != null) l.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
        }
        await l.load();
      }
    }
  });
  setUp(() {
    calls.clear();
    cut.clear();
    answers
      ..clear()
      ..addAll({'my_profile': {...fx['my_profile'] as Map<String, dynamic>, 'party': null, 'active_match': null}, 'party_state': fx['party_state'], 'match_results': fx['match_results']});
  });

  testWidgets('sign in', (t) async {
    await open(t, const AuthScreen());
    await shoot(t, '01_sign_in');
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('home and every tab', (t) async {
    await open(t, const Shell());
    expect(find.text('PLAY'), findsOneWidget);
    await shoot(t, '02_home');
    for (final (i, tab) in const ['Play', 'Profile', 'Shop', 'Settings'].indexed) {
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      for (var k = 0; k < 6; k++) {
        await t.pump(const Duration(milliseconds: 120));
      }
      await shoot(t, '0${i + 3}_${tab.toLowerCase()}');
      expect(t.takeException(), isNull, reason: tab);
    }
    await close(t);
  });

  testWidgets('host lobby can start; guest lobby can only ready up', (t) async {
    await open(t, const LobbyScreen());
    expect(find.text('START MATCH'), findsOneWidget);
    await shoot(t, '07_lobby');
    await close(t);
    answers['party_state'] = fx['party_guest'];
    await open(t, const LobbyScreen());
    expect(find.text('START MATCH'), findsNothing);
    expect(find.byIcon(Icons.person_remove_outlined), findsNothing);
    await close(t);
  });

  testWidgets('host chooses area', (t) async {
    await open(t, AreaScreen(fx['party_state'] as Map<String, dynamic>));
    expect(find.text('FIND SAFE SPOTS'), findsOneWidget);
    await shoot(t, '08_area');
    await close(t);
  });

  testWidgets('preparation', (t) async {
    answers['heartbeat'] = live('prep');
    await open(t, const MatchScreen('m'));
    expect(find.text('TAKE PHOTO'), findsOneWidget);
    expect(find.text('ITEMS'), findsNothing);
    expect(find.byIcon(Icons.storefront), findsNothing);
    await shoot(t, '09_prep');
    await close(t);
  });

  testWidgets('survivor hunt, shop and puzzle', (t) async {
    final s = answers['heartbeat'] = live('survivor');
    await open(t, const MatchScreen('m'));
    expect(find.text('SURVIVOR'), findsOneWidget);
    expect(find.text('TAG'), findsNothing);
    expect(find.text('Danger is close'), findsOneWidget);
    await shoot(t, '10_survivor');
    // Far from the shop: bought items can be used, nothing can be bought.
    expect(find.text('OPEN SHOP'), findsNothing);
    await t.tap(find.text('ITEMS'));
    for (var k = 0; k < 6; k++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('CLOAK'), findsOneWidget);
    expect(find.text('USE'), findsOneWidget);
    expect(find.text('BUY'), findsNothing);
    await t.tap(find.byTooltip('Close'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.byIcon(Icons.storefront));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'OPEN SHOP')).onPressed, isNull, reason: 'too far away');
    await close(t);
    // Standing at the shop.
    answers['heartbeat'] = atShop(live('survivor'));
    await open(t, const MatchScreen('m'));
    await t.tap(find.text('OPEN SHOP'));
    for (var k = 0; k < 6; k++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('LAST CHANCE', skipOffstage: false).evaluate().length + find.text('CLOAK').evaluate().length, greaterThan(0));
    await shoot(t, '11_shop');
    calls.clear();
    await t.tap(find.widgetWithText(OutlinedButton, 'BUY').first);
    await t.pump(const Duration(milliseconds: 50));
    expect(calls.any((c) => c.$1 == 'buy_item' && c.$2['m'] == 'm' && c.$2['item'] == 'decoy'), isTrue);
    await close(t);
    answers['heartbeat'] = live('survivor');
    await open(t, const MatchScreen('m'));
    final o = ((s as Map)['objectives'] as List).firstWhere((x) => (x as Map)['in_range'] == true && x['done'] != true) as Map;
    answers['start_objective'] = {'objective': o['id'], 'kind': 'circuit_adv', 'puzzle': {'n': 5, 'tiles': [10, 12, 5, 3, 6, 3, 5, 9, 5, 3, 5, 3, 6, 10, 5, 3, 5, 3, 5, 9, 5, 3, 5, 3, 3]}, 'solved': false, 'active': 0, 'required': 25};
    await t.tap(find.text('START'));
    for (var k = 0; k < 8; k++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    expect(find.text('Rebuild the main circuit'), findsOneWidget);
    await shoot(t, '12_puzzle');
    expect(t.takeException(), isNull);
    await close(t);
  });

  Future<void> run(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('the match ending under an open sheet leads to the results', (t) async {
    answers['heartbeat'] = live('survivor');
    await open(t, const MatchScreen('m'));
    await t.tap(find.text('ITEMS'));
    await run(t, 4);
    expect(find.text('Your items'), findsOneWidget);
    answers['heartbeat'] = {...live('survivor'), 'phase': 'ended'};
    await run(t, 60);
    expect(find.text('Your items'), findsNothing);
    expect(find.text('SURVIVORS WIN'), findsOneWidget);
    expect(find.byType(MatchScreen, skipOffstage: false), findsNothing, reason: 'nothing left to get stuck on');
    await close(t);
  });

  testWidgets('being caught closes the shop', (t) async {
    answers['heartbeat'] = live('survivor');
    await open(t, const MatchScreen('m'));
    await t.tap(find.text('ITEMS'));
    await run(t, 4);
    answers['heartbeat'] = live('eliminated');
    await run(t, 60);
    expect(find.text('Your items'), findsNothing);
    expect(find.text('YOU HAVE BEEN HUNTED'), findsOneWidget);
    await close(t);
  });

  testWidgets('a match that is gone does not trap the player', (t) async {
    answers['heartbeat'] = {'refuse': 'NO_MATCH'};
    await open(t, Builder(builder: (c) => TextButton(onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: MatchScreen('m')))), child: const Text('enter'))));
    await t.tap(find.text('enter'));
    await run(t, 10);
    expect(find.byType(MatchScreen), findsNothing);
    expect(find.text('enter'), findsOneWidget);
    await close(t);
  });

  testWidgets('the clock does not redraw the map, and an unset radio is not asked for again and again', (t) async {
    answers['heartbeat'] = live('survivor');
    answers['radio'] = {'error': 'RADIO_NOT_CONFIGURED'};
    await open(t, const MatchScreen('m'));
    final map = t.widget(find.byType(GameMap));
    cut.add('heartbeat'); // Only the clock runs now.
    await run(t, 8);
    expect(identical(map, t.widget(find.byType(GameMap))), isTrue);
    cut.clear();
    calls.clear();
    await run(t, 100);
    expect(calls.where((c) => c.$1 == 'heartbeat').length, greaterThan(3));
    expect(calls.where((c) => c.$1 == 'radio').length, lessThanOrEqualTo(1));
    await close(t);
  });

  testWidgets('a solved puzzle survives a lost connection', (t) async {
    final s = answers['heartbeat'] = live('survivor');
    await open(t, const MatchScreen('m'));
    final o = ((s as Map)['objectives'] as List).firstWhere((x) => (x as Map)['in_range'] == true && x['done'] != true) as Map;
    answers['start_objective'] = {'objective': o['id'], 'kind': 'gears', 'puzzle': {'steps': 8, 'links': [[1], [0, 2], [1, 3], [2]], 'gears': [1, 7, 0, 0]}, 'solved': false, 'active': 0, 'required': 25};
    answers['submit_objective'] = {'ok': true, 'done': false, 'active': 3, 'required': 25};
    await t.tap(find.text('START'));
    await run(t, 5);
    cut.add('submit_objective');
    await t.tap(find.byTooltip('Turn gear 1 left'));
    await run(t, 5);
    expect(find.text('Align the gears'), findsOneWidget, reason: 'waits for the server');
    cut.clear();
    await run(t, 15);
    expect(find.text('Align the gears'), findsNothing);
    expect(calls.where((c) => c.$1 == 'submit_objective').length, greaterThanOrEqualTo(2));
    expect(find.byType(MatchScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('a double tap opens one lobby; tabs keep their place', (t) async {
    await open(t, const Shell());
    await t.tap(find.text('CREATE PARTY'));
    await t.tap(find.text('CREATE PARTY'), warnIfMissed: false);
    await run(t, 6);
    expect(calls.where((c) => c.$1 == 'create_party').length, 1);
    expect(find.byType(LobbyScreen, skipOffstage: false), findsOneWidget);
    await close(t);
    await open(t, const Shell());
    Future<void> tab(String n) async {
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(n)));
      await run(t, 3);
    }

    await tab('Profile');
    await t.drag(find.text('Overall').hitTestable(), const Offset(0, -300));
    await run(t, 5);
    final y = t.getTopLeft(find.text('Overall', skipOffstage: false)).dy;
    calls.clear();
    await tab('Home');
    await tab('Profile');
    expect(t.getTopLeft(find.text('Overall', skipOffstage: false)).dy, closeTo(y, 1));
    expect(calls.where((c) => c.$1 == 'my_profile'), isEmpty, reason: 'fresh data is not loaded again');
    await close(t);
  });

  testWidgets('killer hunt with large text on a small phone', (t) async {
    answers['heartbeat'] = live('killer');
    await open(t, const MatchScreen('m'));
    expect(find.text('TAG'), findsOneWidget);
    expect(find.text('ITEMS'), findsNothing);
    expect(find.byIcon(Icons.storefront), findsNothing, reason: 'killers never see the shop');
    expect(find.text('THE HUNT HAS BEGUN'), findsNothing, reason: 'old events are not news after joining');
    await shoot(t, '13_killer');
    await close(t);
    await open(t, const MatchScreen('m'), size: const Size(340, 640), scale: 1.4);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('extraction, eliminated and results', (t) async {
    answers['heartbeat'] = live('extraction');
    await open(t, const MatchScreen('m'));
    expect(find.text('Extraction is active'), findsOneWidget);
    await shoot(t, '14_extraction');
    await close(t);
    answers['heartbeat'] = live('eliminated');
    await open(t, const MatchScreen('m'));
    expect(find.text('YOU HAVE BEEN HUNTED'), findsOneWidget);
    expect(find.byIcon(Icons.mic), findsNothing);
    await shoot(t, '15_hunted');
    await close(t);
    await open(t, const ResultsScreen('m'));
    await t.pump(const Duration(seconds: 2));
    expect(find.text('SURVIVORS WIN'), findsOneWidget);
    await shoot(t, '16_results');
    await close(t);
  });

  /// Latin words still on screen, apart from names and terms that stay the same.
  List<String> english(WidgetTester t) => [
        for (final w in t.widgetList<Text>(find.byType(Text, skipOffstage: false)))
          if (RegExp(r'[A-Za-z]{2,}').hasMatch((w.data ?? '').replaceAll(RegExp(r'Player_\d|^[A-Z0-9]{6}$|HUNTED|GPS|QR|XP|Bluetooth|English|OpenStreetMap contributors'), ''))) w.data!,
      ];

  testWidgets('every screen is Bulgarian and fits a small phone', (t) async {
    Settings.instance.language = 'bg';
    addTearDown(() => Settings.instance.language = 'system');
    const small = Size(340, 640);
    Future<void> check(Widget w, String name, {double scale = 1.2}) async {
      await open(t, w, size: small, scale: scale);
      expect(t.takeException(), isNull, reason: name);
      expect(english(t), isEmpty, reason: name);
      await shoot(t, 'bg_$name');
    }

    await check(const AuthScreen(), 'auth');
    await check(const SafetyScreen(), 'safety');
    await close(t);
    await check(const Shell(), 'home');
    for (final i in [Icons.gps_fixed, Icons.person_outline, Icons.storefront_outlined, Icons.tune]) {
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.byIcon(i)));
      for (var k = 0; k < 6; k++) {
        await t.pump(const Duration(milliseconds: 120));
      }
      expect(t.takeException(), isNull);
      expect(english(t), isEmpty, reason: '$i');
      await shoot(t, 'bg_tab_${i.codePoint}');
    }
    await close(t);
    await check(const LobbyScreen(), 'lobby');
    await close(t);
    await check(AreaScreen(fx['party_state'] as Map<String, dynamic>), 'area');
    await close(t);
    for (final k in ['prep', 'survivor', 'killer', 'extraction', 'eliminated']) {
      answers['heartbeat'] = live(k);
      await check(const MatchScreen('m'), k);
      if (k == 'survivor') {
        await t.tap(find.text('ПРЕДМЕТИ'));
        for (var n = 0; n < 6; n++) {
          await t.pump(const Duration(milliseconds: 120));
        }
        expect(t.takeException(), isNull);
        expect(english(t), isEmpty, reason: 'items');
        await close(t);
        answers['heartbeat'] = atShop(live(k));
        await check(const MatchScreen('m'), 'at_shop');
        await t.tap(find.text('ОТВОРИ'));
        for (var n = 0; n < 6; n++) {
          await t.pump(const Duration(milliseconds: 120));
        }
        expect(t.takeException(), isNull);
        expect(english(t), isEmpty, reason: 'shop');
        await shoot(t, 'bg_shop');
      }
      await close(t);
    }
    await check(const ResultsScreen('m'), 'results');
    await close(t);
  });

  // Pictures for people, with the real street map and a sample match in a public park:
  // flutter test test/screens_test.dart --plain-name 'map pictures' --dart-define=SHOTS=<folder>
  testWidgets('map pictures', (t) async {
    HttpOverrides.global = null;
    const lat = 42.6828, lng = 23.3445;
    Object? move(Object? v, [double k = 1.7]) => switch (v) {
          Map m => () {
              final j = m['in_range'] == true ? 1.0 : k;
              return {for (final e in m.entries) '${e.key}': e.key == 'lat' && e.value is num ? lat + ((e.value as num) - 45) * j : e.key == 'lng' && e.value is num ? lng + ((e.value as num) - 25) * j : move(e.value, k)};
            }(),
          List l => [for (final x in l) move(x, k)],
          _ => v,
        };
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final c in ['flutter.baseflow.com/geolocator', 'flutter.baseflow.com/geolocator_android']) {
      messenger.setMockMethodCallHandler(MethodChannel(c), (m) async => switch (m.method) { 'isLocationServiceEnabled' => true, 'checkPermission' || 'requestPermission' => 3, _ => null });
    }
    for (final c in ['flutter.baseflow.com/geolocator_updates', 'flutter.baseflow.com/geolocator_updates_android']) {
      messenger.setMockStreamHandler(EventChannel(c), MockStreamHandler.inline(onListen: (_, sink) => sink.success({'latitude': lat, 'longitude': lng, 'timestamp': DateTime.now().millisecondsSinceEpoch, 'accuracy': 4.0, 'altitude': 0.0, 'altitude_accuracy': 0.0, 'heading': 0.0, 'heading_accuracy': 0.0, 'speed': 0.0, 'speed_accuracy': 0.0, 'is_mocked': false})));
    }
    Future<void> tiles([int rounds = 12]) async {
      for (var i = 0; i < rounds; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 120));
      }
    }

    final party = answers['party_state'] = move(fx['party_state'], 2)! as Map<String, dynamic>;
    answers['safe-points'] = {'stored': 24};
    await open(t, AreaScreen(party));
    await tiles(70); // the first map tiles come over the network
    await shoot(t, 'map_1_area');
    await t.tap(find.text('FIND SAFE SPOTS'));
    await tiles();
    await shoot(t, 'map_2_spots');
    await close(t);
    for (final (n, k) in ['prep', 'survivor', 'killer', 'extraction'].indexed) {
      answers['heartbeat'] = move(live(k));
      await open(t, const MatchScreen('m'));
      await tiles();
      await shoot(t, 'map_${n + 3}_$k');
      if (k == 'survivor') {
        await close(t);
        answers['heartbeat'] = atShop(move(live(k))! as Map<String, dynamic>);
        await open(t, const MatchScreen('m'));
        await tiles();
        await shoot(t, 'map_7_at_shop');
        await t.tap(find.text('OPEN SHOP'));
        await tiles();
        await shoot(t, 'map_8_shop');
      }
      await close(t);
    }
  }, skip: shots.isEmpty);

  testWidgets('changing the language updates the open screen', (t) async {
    await open(t, ListenableBuilder(listenable: Settings.instance, builder: (_, _) => Lang(code: languageCode, child: const Shell())));
    expect(find.text('Home'), findsOneWidget);
    Settings.instance.language = 'bg';
    addTearDown(() => Settings.instance.language = 'system');
    await t.pump();
    await t.pump();
    expect(find.text('Начало'), findsOneWidget);
    expect(find.text('ИГРАЙ'), findsOneWidget);
    await close(t);
  });
}
