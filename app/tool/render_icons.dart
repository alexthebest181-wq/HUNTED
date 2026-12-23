// Renders every app icon from the logo painter. Run: flutter test tool/render_icons.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hunted/core/brand.dart';
import 'package:hunted/core/theme.dart';

Future<void> render(String path, int px, {double symbol = .72}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, px.toDouble(), px.toDouble()), Paint()..color = C.bg);
  final h = px * symbol, w = h * 100 / 120;
  c.translate((px - w) / 2, (px - h) / 2 + h * .03);
  const SymbolPainter().paint(c, Size(w, h));
  final img = await rec.endRecording().toImage(px, px);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  testWidgets('render icons', (t) async {
    await t.runAsync(() async {
      const res = 'android/app/src/main/res';
      for (final (d, px) in const [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]) {
        await render('$res/mipmap-$d/ic_launcher.png', px);
      }
      final ios = Directory('ios/Runner/Assets.xcassets/AppIcon.appiconset');
      for (final f in ios.listSync().whereType<File>().where((f) => f.path.endsWith('.png'))) {
        final m = RegExp(r'Icon-App-([\d.]+)x[\d.]+@(\d)x').firstMatch(f.path)!;
        await render(f.path, (double.parse(m[1]!) * int.parse(m[2]!)).round());
      }
      for (final (n, px) in const [('LaunchImage', 160), ('LaunchImage@2x', 320), ('LaunchImage@3x', 480)]) {
        await render('ios/Runner/Assets.xcassets/LaunchImage.imageset/$n.png', px, symbol: .95);
      }
      await render('../branding/hunted-icon-1024.png', 1024);
    });
  });
}
