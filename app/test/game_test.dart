import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hunted/core/config.dart';
import 'package:hunted/core/settings.dart';
import 'package:hunted/core/theme.dart';
import 'package:hunted/puzzles/puzzles.dart';
import 'package:hunted/screens/auth.dart';
import 'package:hunted/screens/results.dart';
import 'package:hunted/screens/shell.dart';
import 'package:hunted/services/api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(Widget w, {double scale = 1}) => MaterialApp(theme: huntedTheme(), builder: (c, x) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: x!), home: w);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'vibration': false, 'effects': 0.0});
    await Settings.instance.load();
  });

  void phone(WidgetTester t, [Size s = const Size(360, 740)]) {
    t.view.physicalSize = s * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  test('circuit rules match the server', () {
    expect(rotate(8, 1), 1);
    expect(rotate(3, 1), 6);
    expect(rotate(5, 2), 5);
    // 2x2: right, down, right.
    expect(trace(2, [10, 12, 5, 3]).done, isTrue);
    expect(trace(2, [10, 3, 5, 3]).done, isFalse);
    expect(trace(2, [5, 12, 5, 3]).lit, isEmpty);
  });

  test('gears turn neighbours the other way', () {
    expect(turnGear([0, 0, 0, 0], [[1], [0, 2], [1, 3], [2]], 1, 1), [7, 1, 7, 0]);
  });

  test('party codes', () {
    expect(readPartyCode('hunted:ABC234'), 'ABC234');
    expect(readPartyCode(' abc234 '), 'ABC234');
    expect(readPartyCode('https://example.com'), isNull);
    expect(readPartyCode(null), isNull);
  });

  test('server settings refuse the secret key', () {
    expect(AppConfig.problem('https://a.supabase.co', 'sb_publishable_0123456789'), isNull);
    expect(AppConfig.problem('https://a.supabase.co', 'sb_secret_${'x' * 20}'), contains('secret'));
    expect(AppConfig.problem('http://a.supabase.co', 'sb_publishable_0123456789'), isNotNull);
  });

  test('every refusal has a readable message', () {
    for (final c in ['TOO_FAR', 'NOT_ENOUGH_COINS', 'NO_ONE_CLOSE', 'NEED_4_PLAYERS']) {
      expect('${GameError(c)}', isNot(contains('Something went wrong')));
    }
  });

  final puzzles = <String, Json>{
    'circuit': {'n': 3, 'tiles': [5, 3, 5, 3, 5, 3, 5, 3, 5]},
    'circuit_adv': {'n': 5, 'tiles': List.filled(25, 3)},
    'memory': {'pads': 4, 'seq': [0, 1]},
    'memory_master': {'pads': 9, 'seq': [4, 8]},
    'container': {'digits': 3},
    'override': {'digits': 4, 'clues': ['Digit 3 is 5 minus 2.', 'Digit 1 is 2 more than digit 3.', 'Digits 1 and 2 add up to 9.', 'Digit 4 is the gap between digits 1 and 2.']},
    'tiles': {'tiles': [2, 1, 3, 4, 5, 6, 7, 8, 9]},
    'signal': {'freq': 40, 'gain': 60, 'tolerance': 3},
    'gears': {'steps': 8, 'links': [[1], [0, 2], [1, 3], [2]], 'gears': [1, 7, 0, 0]},
  };
  for (final e in puzzles.entries) {
    testWidgets('${e.key} fits a small phone with large text', (t) async {
      phone(t);
      await t.pumpWidget(app(Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(20), child: PuzzleView(kind: e.key, data: e.value, submit: (_) async => {'ok': true}))), scale: 1.4));
      await t.pump(const Duration(seconds: 6));
      await t.pump(const Duration(seconds: 6));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('swapping two tiles solves and submits the swap', (t) async {
    phone(t);
    List<dynamic>? sent;
    await t.pumpWidget(app(Scaffold(body: PuzzleView(kind: 'tiles', data: puzzles['tiles']!, submit: (a) async {
      sent = a;
      return {'ok': true};
    }))));
    await t.tap(find.text('2'));
    await t.pump();
    await t.tap(find.text('1'));
    await t.pump();
    expect(sent, [[0, 1]]);
  });

  testWidgets('one turn aligns the gears', (t) async {
    phone(t);
    List<dynamic>? sent;
    await t.pumpWidget(app(Scaffold(body: PuzzleView(kind: 'gears', data: puzzles['gears']!, submit: (a) async {
      sent = a;
      return {'ok': true};
    }))));
    await t.tap(find.byTooltip('Turn gear 1 left'));
    await t.pump();
    expect(sent, [[0, -1]]);
  });

  testWidgets('the lock shows the server hints', (t) async {
    phone(t);
    await t.pumpWidget(app(Scaffold(body: PuzzleView(kind: 'container', data: puzzles['container']!, submit: (_) async => {'ok': false, 'hints': ['higher', 'correct', 'lower']}))));
    await t.tap(find.text('TRY CODE'));
    await t.pump();
    expect(find.text('▲ higher'), findsOneWidget);
    expect(find.text('✓ right'), findsOneWidget);
  });

  testWidgets('results fit and show the level-up', (t) async {
    phone(t);
    final r = jsonDecode('{"winner":"survivor","duration":612,"team":"survivor","role":"Ghost","status":"escaped","objectives":3,"hard":1,"tags":0,"survival":600,"coins":275,"xp":450,"level_before":1,"level":{"level":2,"xp":120,"needed":500,"total":620},"team_stats":{"objectives":7,"escaped":2,"eliminated":3,"survivors":5,"killers":1},"achievements":[{"name":"Way Out","description":"Escape as a Survivor"}]}');
    await t.pumpWidget(app(ResultsScreen('x', preset: Map.from(r as Map)), scale: 1.4));
    await t.pumpAndSettle();
    expect(find.text('SURVIVORS WIN'), findsOneWidget);
    expect(find.text('LEVEL 2 REACHED'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('setup and safety screens fit', (t) async {
    phone(t);
    await t.pumpWidget(app(ServerSetup(onDone: () {}), scale: 1.4));
    await t.scrollUntilVisible(find.text('CONNECT'), 120, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('CONNECT'));
    await t.pump();
    expect(find.textContaining('should look like'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(app(const SafetyScreen(), scale: 1.4));
    await t.pump();
    expect(find.text('I WILL PLAY SAFELY'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
