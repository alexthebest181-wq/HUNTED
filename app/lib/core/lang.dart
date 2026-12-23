import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart' as m;
import 'package:material_ui/material_ui.dart' show BuildContext, InheritedWidget, StatelessWidget, TextAlign, TextOverflow, TextStyle, Widget;

import 'lang_bg.dart';
import 'settings.dart';

/// The app is written in English. Other languages are dictionaries keyed by the English text, so a
/// missing entry shows English instead of breaking. To add a language, copy lang_bg.dart and list it here.
const languages = {'system': 'Same as phone', 'en': 'English', 'bg': 'Български'};
const _dictionaries = {'bg': bulgarian};

String get languageCode {
  final l = Settings.instance.language;
  final code = l == 'system' ? PlatformDispatcher.instance.locale.languageCode : l;
  return _dictionaries.containsKey(code) ? code : 'en';
}

/// Tells widgets below it when the language changes. Placed above the navigator in main.dart.
class Lang extends InheritedWidget {
  const Lang({super.key, required this.code, required super.child});
  final String code;
  static void watch(BuildContext c) => c.dependOnInheritedWidgetOfExactType<Lang>();
  @override
  bool updateShouldNotify(Lang old) => old.code != code;
}

/// Used instead of Flutter's Text everywhere, so all text is translated in one place.
class Text extends StatelessWidget {
  const Text(this.data, {super.key, this.style, this.textAlign, this.overflow, this.raw = false});
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final TextOverflow? overflow;

  /// For words players wrote themselves, such as usernames.
  final bool raw;
  @override
  Widget build(BuildContext context) {
    Lang.watch(context);
    return m.Text(raw ? data : tr(data), style: style, textAlign: textAlign, overflow: overflow);
  }
}

String tr(String s) => translate(s, languageCode);

String translate(String s, String code) {
  final d = _dictionaries[code];
  return d == null ? s : _find(s, d) ?? s;
}

String? _find(String s, Map<String, String> d) {
  final exact = d[s];
  if (exact != null) return exact;
  for (final t in _templates[d] ??= [for (final e in d.entries) if (e.key.contains('{')) _Template(e.key, e.value)]) {
    final r = t.apply(s, d);
    if (r != null) return r;
  }
  // Joined pieces such as "Level 3, Veteran, Host". Player-written messages contain ": " and are left alone.
  for (final sep in const ['\n', ', ']) {
    if (s.contains(sep) && !s.contains(': ')) {
      final parts = s.split(sep), out = [for (final p in parts) _find(p, d)];
      if (out.any((x) => x != null)) return [for (var i = 0; i < parts.length; i++) out[i] ?? parts[i]].join(sep);
    }
  }
  return null;
}

final _templates = <Map<String, String>, List<_Template>>{};

/// "{n}" is a number, "{}" is text that is translated too, "{u}" is player text that is not.
/// The translation refers to them in order as {0}, {1}.
class _Template {
  _Template(String key, this.to)
      : kinds = [for (final x in RegExp(r'\{[nu]?\}').allMatches(key)) x.group(0)!],
        from = RegExp('^${RegExp.escape(key).replaceAll(r'\{n\}', r'(\d+)').replaceAll(r'\{u\}', '(.+?)').replaceAll(r'\{\}', '(.+?)')}\$');
  final RegExp from;
  final String to;
  final List<String> kinds;
  String? apply(String s, Map<String, String> d) {
    final x = from.firstMatch(s);
    if (x == null) return null;
    return to.replaceAllMapped(RegExp(r'\{(\d)\}'), (r) {
      final i = int.parse(r.group(1)!), v = x.group(i + 1)!;
      return kinds[i] == '{}' ? _find(v, d) ?? v : v;
    });
  }
}
