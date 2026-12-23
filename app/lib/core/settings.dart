import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Settings extends ChangeNotifier {
  Settings._();
  static final instance = Settings._();
  SharedPreferences? _p;

  Future<void> load() async => _p = await SharedPreferences.getInstance();

  T _get<T>(String k, T d) => (_p?.get(k) as T?) ?? d;
  void _set(String k, Object v) {
    if (v is bool) _p?.setBool(k, v);
    if (v is double) _p?.setDouble(k, v);
    if (v is String) _p?.setString(k, v);
    notifyListeners();
  }

  /// 'system' or a language code from lang.dart.
  String get language => _get('language', 'system');
  set language(String v) => _set('language', v);
  bool get alerts => _get('alerts', true);
  set alerts(bool v) => _set('alerts', v);
  double get textScale => _get('textScale', 1.0);
  set textScale(double v) => _set('textScale', v);
  bool get highContrast => _get('highContrast', false);
  set highContrast(bool v) => _set('highContrast', v);
  bool get vibration => _get('vibration', true);
  set vibration(bool v) => _set('vibration', v);
  double get effects => _get('effects', 0.8);
  set effects(double v) => _set('effects', v);
  bool get radioStatic => _get('radioStatic', true);
  set radioStatic(bool v) => _set('radioStatic', v);
  bool get batterySaver => _get('batterySaver', false);
  set batterySaver(bool v) => _set('batterySaver', v);
  bool get darkMap => _get('darkMap', true);
  set darkMap(bool v) => _set('darkMap', v);
  bool get bluetooth => _get('bluetooth', true);
  set bluetooth(bool v) => _set('bluetooth', v);

  /// Radio button position as fractions of the free space.
  double get radioX => _get('radioX', 1.0);
  double get radioY => _get('radioY', 1.0);
  void moveRadio(double x, double y) {
    _p?.setDouble('radioX', x.clamp(0.0, 1.0));
    _set('radioY', y.clamp(0.0, 1.0));
  }
}
