import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/settings.dart';

/// Bluetooth evidence for tagging. Survivors broadcast a random per-match token; a Killer listens
/// for two seconds when pressing TAG. The server decides what the evidence is worth.
class ProximityService {
  final _peripheral = FlutterBlePeripheral();
  String? _token;

  Future<bool> _allowed({required bool advertise}) async {
    if (!Settings.instance.bluetooth) return false;
    if (Platform.isAndroid) {
      final r = await [advertise ? Permission.bluetoothAdvertise : Permission.bluetoothScan, Permission.bluetoothConnect].request();
      return r.values.every((s) => s.isGranted);
    }
    return (await Permission.bluetooth.request()).isGranted;
  }

  Future<void> advertise(String token) async {
    if (_token == token) return;
    _token = token;
    try {
      if (!await _allowed(advertise: true) || !await _peripheral.isSupported) return;
      await _peripheral.start(advertiseData: AdvertiseDataCore(serviceUuid: token));
    } catch (e) {
      debugPrint('ble advertise: $e'); // GPS-only tagging still works.
    }
  }

  Future<List<Map<String, dynamic>>> scan() async {
    final seen = <String, int>{};
    try {
      if (!await _allowed(advertise: false)) return [];
      final sub = FlutterReactiveBle().scanForDevices(withServices: [], scanMode: ScanMode.lowLatency, requireLocationServicesEnabled: false).listen((d) {
        for (final u in d.serviceUuids) {
          final id = '$u'.toLowerCase();
          if (id.length == 36 && d.rssi < 0 && d.rssi > (seen[id] ?? -999)) seen[id] = d.rssi;
        }
      }, onError: (Object e) => debugPrint('ble scan: $e'));
      await Future<void>.delayed(const Duration(seconds: 2));
      await sub.cancel();
    } catch (e) {
      debugPrint('ble scan: $e');
    }
    return [for (final e in seen.entries.take(40)) {'token': e.key, 'rssi': e.value}];
  }

  Future<void> stop() async {
    if (_token == null) return;
    _token = null;
    try {
      await _peripheral.stop();
    } catch (e) {
      debugPrint('ble stop: $e');
    }
  }
}
