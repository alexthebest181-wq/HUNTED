import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hunted/core/lang.dart';
import 'package:hunted/core/lang_bg.dart';

void main() {
  String bg(String s) => translate(s, 'bg');

  test('numbers, nested words and joined pieces translate', () {
    expect(bg('Radius 100 m'), 'Радиус 100 м');
    expect(bg('Won as Ghost'), 'Победа като Призрак');
    expect(bg('Level 3, Veteran, Host'), 'Ниво 3, Ветеран, Домакин');
    expect(bg('SABOTAGE\n12 s'), 'САБОТАЖ\n12 с');
    expect(bg('Match ends in 04:09 at the latest'), 'Мачът свършва най-късно след 04:09');
    expect(bg('Waiting for 1 more player'), 'Чакаме още 1 играч');
  });

  test('player names and messages are left alone', () {
    expect(bg('Killer, Nearby'), 'Killer, наблизо');
    expect(bg('Remove Ghost?'), 'Да премахна ли Ghost?');
    expect(bg('Ghost: Ready, Hunt'), 'Ghost: Ready, Hunt');
  });

  test('English stays as written', () => expect(translate('Radius 100 m', 'en'), 'Radius 100 m'));

  test('every placeholder in a translation exists in its English text', () {
    for (final e in bulgarian.entries) {
      final n = RegExp(r'\{[nu]?\}').allMatches(e.key).length;
      expect({for (final x in RegExp(r'\{(\d)\}').allMatches(e.value)) int.parse(x[1]!)}, {for (var i = 0; i < n; i++) i}, reason: e.key);
    }
  });

  test('every role, item, cosmetic and achievement from the server has a translation', () {
    final sql = File('../supabase/migrations/20261223000002_balance.sql').readAsStringSync();
    final data = sql.substring(sql.indexOf('insert into game.items'));
    final words = [for (final x in RegExp(r"'((?:[^']|'')*)'").allMatches(data)) x[1]!.replaceAll("''", "'")].where((s) => RegExp(r'^[A-Z]').hasMatch(s)).toSet();
    expect(words.length, greaterThan(80));
    expect([for (final w in words) if (bg(w) == w) w], isEmpty);
  });

  test('every plain text in the source has a translation', () {
    final missing = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart') && !f.path.contains('lang'))) {
      final s = f.readAsStringSync();
      for (final x in RegExp(r"(?:Text|tr|Label|say|toast|head|stat|row|_hint|_card|sw|tile|Problem|Busy)\((?:context, |text: |Icons\.\w+, )?'([^'$\\]+)'").allMatches(s)) {
        final w = x[1]!;
        if (RegExp('[a-z]{3}|[A-Z]{3}').hasMatch(w) && w != 'HUNTED' && bg(w) == w) missing.add(w);
      }
    }
    expect(missing, isEmpty);
  });
}
